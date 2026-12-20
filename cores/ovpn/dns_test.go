// SPDX-License-Identifier: AGPL-3.0-or-later
package main

import (
	"context"
	"net"
	"net/netip"
	"sync/atomic"
	"testing"
	"time"

	"golang.org/x/net/dns/dnsmessage"
)

// fakeDNS answers A queries with 93.184.216.34 (TTL 120); it drops the first [drop] questions.
func fakeDNS(t *testing.T, drop int32, rcode dnsmessage.RCode) (netip.AddrPort, *atomic.Int32) {
	pc, err := net.ListenPacket("udp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { pc.Close() })
	var seen atomic.Int32
	go func() {
		buf := make([]byte, 1500)
		for {
			n, from, err := pc.ReadFrom(buf)
			if err != nil {
				return
			}
			if seen.Add(1) <= drop {
				continue
			}
			var m dnsmessage.Message
			if m.Unpack(buf[:n]) != nil {
				continue
			}
			m.Header.Response = true
			m.Header.RCode = rcode
			if rcode == dnsmessage.RCodeSuccess {
				m.Answers = []dnsmessage.Resource{
					{Header: dnsmessage.ResourceHeader{Name: m.Questions[0].Name, Type: dnsmessage.TypeCNAME, Class: dnsmessage.ClassINET, TTL: 300},
						Body: &dnsmessage.CNAMEResource{CNAME: dnsmessage.MustNewName("edge.example.net.")}},
					{Header: dnsmessage.ResourceHeader{Name: dnsmessage.MustNewName("edge.example.net."), Type: dnsmessage.TypeA, Class: dnsmessage.ClassINET, TTL: 120},
						Body: &dnsmessage.AResource{A: [4]byte{93, 184, 216, 34}}},
				}
			}
			b, _ := m.Pack()
			pc.WriteTo(b, from)
		}
	}()
	return netip.MustParseAddrPort(pc.LocalAddr().String()), &seen
}

func udpDial(srv netip.AddrPort) (net.Conn, error) { return net.Dial("udp", srv.String()) }

func TestLookup4Lossy(t *testing.T) {
	// first two questions are lost: the resend gets the answer well before netstack's 5 s timeout
	srv, seen := fakeDNS(t, 2, dnsmessage.RCodeSuccess)
	t0 := time.Now()
	a, ttl, err := lookup4(context.Background(), udpDial, []netip.AddrPort{srv}, "www.example.com")
	if err != nil {
		t.Fatal(err)
	}
	if len(a) != 1 || a[0].String() != "93.184.216.34" || ttl != 120*time.Second {
		t.Fatalf("got %v ttl %s", a, ttl)
	}
	if el := time.Since(t0); el > 3*time.Second || seen.Load() < 3 {
		t.Fatalf("took %s, %d questions", el, seen.Load())
	}
}

func TestLookup4TwoServers(t *testing.T) {
	dead, _ := fakeDNS(t, 1000, dnsmessage.RCodeSuccess)
	ok, _ := fakeDNS(t, 0, dnsmessage.RCodeSuccess)
	t0 := time.Now()
	a, _, err := lookup4(context.Background(), udpDial, []netip.AddrPort{dead, ok}, "a.example.org.")
	if err != nil || len(a) != 1 || time.Since(t0) > time.Second {
		t.Fatalf("%v %v %s", a, err, time.Since(t0))
	}
}

func TestLookup4Errors(t *testing.T) {
	nx, _ := fakeDNS(t, 0, dnsmessage.RCodeNameError)
	if _, _, err := lookup4(context.Background(), udpDial, []netip.AddrPort{nx}, "nope.example"); err == nil {
		t.Fatal("NXDOMAIN must fail")
	}
	dead, _ := fakeDNS(t, 1000, dnsmessage.RCodeSuccess)
	ctx, cancel := context.WithTimeout(context.Background(), 1500*time.Millisecond)
	defer cancel()
	t0 := time.Now()
	if _, _, err := lookup4(ctx, udpDial, []netip.AddrPort{dead}, "x.example"); err == nil || time.Since(t0) > 3*time.Second {
		t.Fatalf("dead server: %v after %s", err, time.Since(t0))
	}
}

func TestDNSCache(t *testing.T) {
	var c dnsCache
	a := []netip.Addr{netip.MustParseAddr("1.2.3.4")}
	c.put("h", a, time.Second) // clamped up to dnsMinTTL
	if got := c.get("h"); len(got) != 1 {
		t.Fatal("cache miss")
	}
	c.mu.Lock()
	e := c.m["h"]
	c.mu.Unlock()
	if d := time.Until(e.exp); d < dnsMinTTL-time.Second || d > dnsMinTTL {
		t.Fatalf("ttl %s", d)
	}
	c.put("old", a, time.Hour)
	c.mu.Lock()
	if d := time.Until(c.m["old"].exp); d > dnsMaxTTL {
		t.Fatalf("ttl not capped: %s", d)
	}
	c.m["old"] = dnsEntry{addrs: a, exp: time.Now().Add(-time.Second)}
	c.mu.Unlock()
	if c.get("old") != nil {
		t.Fatal("expired entry returned")
	}
}
