// SPDX-License-Identifier: AGPL-3.0-or-later
package main

import (
	"context"
	"errors"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func prep(id, host string) *prepared {
	return &prepared{cand: Candidate{ID: id, Label: id}, meta: Meta{Host: host}}
}

const kb = 1024.0

func TestShouldSwitch(t *testing.T) {
	cases := []struct {
		cur, best float64
		want      bool
	}{
		{100 * kb, 130 * kb, false}, // +30% but only 30 KB/s more: noise
		{200 * kb, 259 * kb, false}, // +29.5%
		{200 * kb, 260 * kb, true},  // +30%, +60 KB/s
		{200 * kb, 400 * kb, true},
		{1000 * kb, 1200 * kb, false}, // +20%
		{1000 * kb, 1400 * kb, true},
		{20 * kb, 60 * kb, false}, // 3x, but the spare itself is below the minimum speed
		{20 * kb, 70 * kb, true},  // 3.5x, +50 KB/s, above the minimum
		{0, 70 * kb, true},        // current download failed, a spare works well
		{0, 40 * kb, false},       // ... but not when the spare is slow too
		{500 * kb, 500 * kb, false},
		{500 * kb, 100 * kb, false},
	}
	for _, c := range cases {
		if got := shouldSwitch(c.cur, c.best); got != c.want {
			t.Errorf("shouldSwitch(%.0f KB/s, %.0f KB/s) = %v, want %v", c.cur/kb, c.best/kb, got, c.want)
		}
	}
}

func TestPickProbeSet(t *testing.T) {
	var spares []*prepared
	// 3 servers in 1.2.3.x, the current host on another port, then 12 different networks
	spares = append(spares, prep("a1", "1.2.3.1"), prep("a2", "1.2.3.2"), prep("a3", "1.2.3.3"), prep("cur-udp", "9.9.9.9"))
	for i := 0; i < 12; i++ {
		spares = append(spares, prep(fmt.Sprintf("n%d", i), fmt.Sprintf("10.0.%d.1", i)))
	}
	got := pickProbeSet(spares, "9.9.9.9", 10)
	if len(got) != 10 {
		t.Fatalf("got %d probes, want 10", len(got))
	}
	ids := []string{}
	for _, p := range got {
		ids = append(ids, p.cand.ID)
	}
	want := "a1 a2 n0 n1 n2 n3 n4 n5 n6 n7"
	if strings.Join(ids, " ") != want {
		t.Fatalf("probe set %q, want %q", strings.Join(ids, " "), want)
	}
	if n := len(pickProbeSet(spares[:3], "", 10)); n != probesPer24 {
		t.Fatalf("one /24: %d probes, want %d", n, probesPer24)
	}
	if n := len(pickProbeSet(spares, "x", 0)); n != 0 {
		t.Fatalf("n=0: %d probes", n)
	}
	if n := len(pickProbeSet(nil, "x", 10)); n != 0 {
		t.Fatalf("no spares: %d probes", n)
	}
}

func TestNet24(t *testing.T) {
	for in, want := range map[string]string{"1.2.3.4": "1.2.3", "219.100.37.9": "219.100.37", "vpn.example.org": "vpn.example.org", "::1": "::1"} {
		if got := net24(in); got != want {
			t.Errorf("net24(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestRankMeasuredAndSpareOrder(t *testing.T) {
	a, b, c, d, e, cur := prep("a", "1.1.1.1"), prep("b", "2.2.2.2"), prep("c", "3.3.3.3"), prep("d", "4.4.4.4"), prep("e", "5.5.5.5"), prep("cur", "6.6.6.6")
	ms := []measurement{
		{p: a, bps: 100 * kb, rtt: 200 * time.Millisecond},
		{p: b, bps: 500 * kb, rtt: 300 * time.Millisecond},
		{p: c, err: errors.New("bad auth")},
		{p: d, bps: 480 * kb, rtt: 90 * time.Millisecond}, // within 10% of b, lower latency -> first
	}
	r := rankMeasured(ms)
	if len(r) != 3 || r[0].p != d || r[1].p != b || r[2].p != a {
		t.Fatalf("rank: %v", r)
	}
	// old spare order: c a b d e; e was not measured this round
	order := spareOrder([]*prepared{c, a, b, d, e, cur}, r, []*prepared{c}, cur)
	got := []string{}
	for _, p := range order {
		got = append(got, p.cand.ID)
	}
	if strings.Join(got, " ") != "d b a e c" {
		t.Fatalf("spare order %v, want d b a e c", got)
	}
}

func TestMeasureVia(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/slow":
			w.Write(make([]byte, 1024)) // too little data
		case "/down":
			w.Write(make([]byte, 300*1024))
		case "/range":
			if r.Header.Get("Range") != "bytes=0-65535" {
				http.Error(w, "no range", 400)
				return
			}
			w.Header().Set("Content-Range", "bytes 0-65535/1048576")
			w.WriteHeader(http.StatusPartialContent)
			w.Write(make([]byte, 64*1024))
		default:
			http.NotFound(w, r)
		}
	}))
	defer srv.Close()
	d := (&net.Dialer{}).DialContext
	ctx := context.Background()
	m := measureVia(ctx, d, []string{srv.URL + "/missing?b=%d", srv.URL + "/slow", srv.URL + "/down"}, 256*1024, 3*time.Second)
	if !m.ok() {
		t.Fatalf("measure failed: %v", m.err)
	}
	if m.bytes != 256*1024 {
		t.Fatalf("read %d bytes, want the 256 KB cap", m.bytes)
	}
	if m.bps <= 0 || m.rtt <= 0 {
		t.Fatalf("bps %f rtt %s", m.bps, m.rtt)
	}
	if m := measureVia(ctx, d, []string{srv.URL + "/range"}, 64*1024, time.Second); !m.ok() || m.bytes != 64*1024 {
		t.Fatalf("206 range answer: %+v", m)
	}
	if m := measureVia(ctx, d, []string{srv.URL + "/slow"}, 256*1024, time.Second); m.ok() {
		t.Fatal("1 KB download must not count as a measurement")
	}
}

func TestMeasureTimeLimit(t *testing.T) {
	// a server that trickles: the download stops at the time limit and the speed is what arrived
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		f := w.(http.Flusher)
		for i := 0; i < 100; i++ {
			if _, err := w.Write(make([]byte, 16*1024)); err != nil {
				return
			}
			f.Flush()
			time.Sleep(100 * time.Millisecond)
		}
	}))
	defer srv.Close()
	t0 := time.Now()
	m := measureVia(context.Background(), (&net.Dialer{}).DialContext, []string{srv.URL}, 10<<20, time.Second)
	if el := time.Since(t0); el > 3*time.Second {
		t.Fatalf("limit not applied: %s", el)
	}
	if !m.ok() || m.bps > 400*kb || m.bps < 60*kb {
		t.Fatalf("trickle measurement %+v", m)
	}
}

func TestCurrentSpeed(t *testing.T) {
	ok := func(bps float64, rtt time.Duration) measurement { return measurement{bps: bps, rtt: rtt, bytes: 1} }
	bad := measurement{err: errors.New("timeout")}
	if m := currentSpeed(ok(200*kb, 300*time.Millisecond), ok(100*kb, 200*time.Millisecond)); m.bps != 150*kb || m.rtt != 200*time.Millisecond {
		t.Fatalf("mean: %+v", m)
	}
	// a check that stalled counts as 0
	if m := currentSpeed(bad, ok(180*kb, 0)); !m.ok() || m.bps != 90*kb {
		t.Fatalf("one failed: %+v", m)
	}
	if m := currentSpeed(bad, bad); m.ok() {
		t.Fatalf("both failed: %+v", m)
	}
	// e2e case: current stalled once (0 + 177 KB/s), spare at 140 KB/s -> clearly better
	cur := currentSpeed(bad, ok(177*kb, 0))
	if !shouldSwitch(cur.bps, 140*kb) {
		t.Fatal("expected a switch")
	}
}
