// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Background best-server pick (v2.1.0 build 14).
//
// The engine connects to the FIRST server whose data channel works, so the user is online quickly.
// Then, while connected, it speed-checks up to [options.bestN] spare servers (real OpenVPN sessions,
// handshakes in parallel, staggered, one at a time per /24 network) with a small download each,
// measured one after another so they do not compete for the phone's link, and moves new
// connections to the fastest one only when it is clearly faster than the current server
// ([shouldSwitch]). The switch keeps the SOCKS5 port and the Android tunnel: new connections go to
// the new server, open ones finish on the old one ([drain]). The measured order becomes the spare
// order for failover. The check runs again after a failover and every [options.bestEvery].
package main

import (
	"bufio"
	"context"
	"crypto/tls"
	"errors"
	"fmt"
	"io"
	"net"
	"net/url"
	"sort"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

const (
	// switchRatio: a spare must be at least this much faster than the current server ...
	switchRatio = 1.30
	// ... and faster by at least this many bytes/s (small absolute differences are noise) ...
	switchMinGain = 32 * 1024
	// ... and reach at least this speed itself.
	switchMinSpeed = 64 * 1024
	// a measurement below this many bytes is not trusted
	measureMinBytes = 32 * 1024
	// at most this many probes per /24 network in one round (VPN Gate hosts share /24s)
	probesPer24 = 2
	// probes start this far apart (CPU/memory of userspace sessions on a phone)
	probeStagger = 700 * time.Millisecond
	// time limit of one whole round
	roundLimit = 150 * time.Second
	// the previous server is closed when its last connection ends, at the latest this long after
	// a switch (long downloads keep running on it meanwhile)
	drainLimit = 10 * time.Minute
)

// measureURLs: small downloads through the tunnel; "%d" is replaced by the byte count when present.
var measureURLs = []string{
	"http://cachefly.cachefly.net/1mb.test",
	"https://speed.cloudflare.com/__down?bytes=%d",
}

// measurement of one server.
type measurement struct {
	p     *prepared
	bps   float64       // bytes per second of the download (0 = failed)
	rtt   time.Duration // TCP connect time through the tunnel (0 = unknown)
	bytes int64
	err   error
}

func (m measurement) ok() bool { return m.err == nil && m.bps > 0 }

// net24 is the /24 network of an IPv4 address ("a.b.c"), else the host itself.
func net24(host string) string {
	if ip := net.ParseIP(host); ip != nil && ip.To4() != nil {
		if i := strings.LastIndexByte(host, '.'); i > 0 {
			return host[:i]
		}
	}
	return host
}

// pickProbeSet: the first [n] spares in order, without the current server's host, at most
// [probesPer24] per /24.
func pickProbeSet(spares []*prepared, currentHost string, n int) []*prepared {
	per := map[string]int{}
	var out []*prepared
	for _, p := range spares {
		if len(out) >= n {
			break
		}
		if p == nil || p.meta.Host == currentHost {
			continue
		}
		k := net24(p.meta.Host)
		if per[k] >= probesPer24 {
			continue
		}
		per[k]++
		out = append(out, p)
	}
	return out
}

// shouldSwitch: is a server measured at [best] bytes/s clearly faster than the current one at [cur]?
func shouldSwitch(cur, best float64) bool {
	if best < switchMinSpeed {
		return false
	}
	if cur <= 0 {
		return true // current server's download failed while a spare works well
	}
	return best >= cur*switchRatio && best-cur >= switchMinGain
}

// currentSpeed: the current server is measured before and after the spares; its speed is the mean
// of both (a check that failed counts as 0: a server that stalls during a check is a worse server),
// its latency the lower one.
func currentSpeed(a, b measurement) measurement {
	if !a.ok() && !b.ok() {
		if b.err != nil {
			return b
		}
		return a
	}
	m := a
	if !m.ok() {
		m = b
	}
	m.err = nil
	m.bps = (a.bps*b2f(a.ok()) + b.bps*b2f(b.ok())) / 2
	m.bytes = a.bytes + b.bytes
	for _, x := range []measurement{a, b} {
		if x.ok() && x.rtt > 0 && (m.rtt == 0 || x.rtt < m.rtt) {
			m.rtt = x.rtt
		}
	}
	return m
}

func b2f(b bool) float64 {
	if b {
		return 1
	}
	return 0
}

// rankMeasured: working servers by speed (within 10% the lower latency wins), failed ones dropped.
func rankMeasured(ms []measurement) []measurement {
	var ok []measurement
	for _, m := range ms {
		if m.ok() {
			ok = append(ok, m)
		}
	}
	sort.SliceStable(ok, func(i, j int) bool {
		a, b := ok[i], ok[j]
		hi, lo := a.bps, b.bps
		if lo > hi {
			hi, lo = lo, hi
		}
		if hi > 0 && lo >= hi*0.9 && a.rtt > 0 && b.rtt > 0 && a.rtt != b.rtt {
			return a.rtt < b.rtt
		}
		return a.bps > b.bps
	})
	return ok
}

// spareOrder: the new failover order: measured working servers fastest first, then the spares
// not measured this round (in their old order), then the ones that failed the check. [exclude]
// (the server in use) is left out.
func spareOrder(old []*prepared, ranked []measurement, failed []*prepared, exclude *prepared) []*prepared {
	seen := map[*prepared]bool{exclude: true}
	var out []*prepared
	add := func(p *prepared) {
		if p != nil && !seen[p] {
			seen[p] = true
			out = append(out, p)
		}
	}
	for _, m := range ranked {
		add(m.p)
	}
	bad := map[*prepared]bool{}
	for _, p := range failed {
		bad[p] = true
	}
	for _, p := range old {
		if !bad[p] {
			add(p)
		}
	}
	for _, p := range failed {
		add(p)
	}
	return out
}

// measureVia downloads up to [maxBytes] (at most [limit] long) through [dial] and returns the
// speed. The clock starts when the request is written (TCP + TLS setup excluded, the first-byte
// wait included); the latency is the TCP connect time through the tunnel.
func measureVia(ctx context.Context, dial func(ctx context.Context, network, addr string) (net.Conn, error),
	urls []string, maxBytes int64, limit time.Duration) measurement {
	var last error = errors.New("no url")
	for _, u := range urls {
		if strings.Contains(u, "%d") {
			u = fmt.Sprintf(u, maxBytes)
		}
		m := measureOne(ctx, dial, u, maxBytes, limit)
		if m.ok() {
			return m
		}
		last = m.err
		if ctx.Err() != nil {
			break
		}
	}
	return measurement{err: last}
}

// measureOne: one plain HTTP/1.1 GET (TLS for https) on a fresh connection through [dial]; a
// small hand-written client keeps net/http out of the engine binary.
func measureOne(parent context.Context, dial func(ctx context.Context, network, addr string) (net.Conn, error),
	rawURL string, maxBytes int64, limit time.Duration) measurement {
	u, err := url.Parse(rawURL)
	if err != nil || (u.Scheme != "http" && u.Scheme != "https") {
		return measurement{err: fmt.Errorf("bad url %q", rawURL)}
	}
	host, port := u.Hostname(), u.Port()
	if port == "" {
		port = map[string]string{"http": "80", "https": "443"}[u.Scheme]
	}
	ctx, cancel := context.WithTimeout(parent, limit+8*time.Second)
	defer cancel()
	t := time.Now()
	c, err := dial(ctx, "tcp", net.JoinHostPort(host, port))
	if err != nil {
		return measurement{err: err}
	}
	rtt := time.Since(t)
	defer c.Close()
	stop := context.AfterFunc(ctx, func() { c.Close() })
	defer stop()
	if u.Scheme == "https" {
		tc := tls.Client(c, &tls.Config{ServerName: host, MinVersion: tls.VersionTLS12, NextProtos: []string{"http/1.1"}})
		if err := tc.HandshakeContext(ctx); err != nil {
			return measurement{err: err}
		}
		c = tc
	}
	// Range: the server sends no more than we read (the data use stays at maxBytes per check)
	req := "GET " + u.RequestURI() + " HTTP/1.1\r\nHost: " + u.Host + "\r\nUser-Agent: Mozilla/5.0\r\n" +
		"Accept: */*\r\nCache-Control: no-cache\r\nRange: bytes=0-" + strconv.FormatInt(maxBytes-1, 10) +
		"\r\nConnection: close\r\n\r\n"
	if _, err := io.WriteString(c, req); err != nil {
		return measurement{err: err}
	}
	t0 := time.Now()
	deadline := t0.Add(limit)
	_ = c.SetReadDeadline(deadline)
	br := bufio.NewReaderSize(c, 32*1024)
	status, err := br.ReadString('\n')
	if err != nil {
		return measurement{err: fmt.Errorf("no answer: %w", err)}
	}
	if f := strings.Fields(status); len(f) < 2 || !strings.HasPrefix(f[0], "HTTP/") || (f[1] != "200" && f[1] != "206") {
		return measurement{err: fmt.Errorf("http: %s", strings.TrimSpace(status))}
	}
	for {
		line, err := br.ReadString('\n')
		if err != nil {
			return measurement{err: fmt.Errorf("headers: %w", err)}
		}
		if line == "\r\n" || line == "\n" {
			break
		}
	}
	// the body (chunk headers of a chunked answer are a few bytes per chunk and count as data)
	n, _ := io.Copy(io.Discard, io.LimitReader(br, maxBytes))
	el := time.Since(t0)
	if n < measureMinBytes {
		return measurement{bytes: n, err: fmt.Errorf("only %d bytes in %s", n, el.Round(time.Millisecond))}
	}
	if el < time.Millisecond {
		el = time.Millisecond
	}
	return measurement{bps: float64(n) / el.Seconds(), rtt: rtt, bytes: n}
}

// measureSession: speed of one live session (the TCP connect time to 1.1.1.1:443 is taken when the
// download's own connect time is unknown or larger, e.g. it included a DNS lookup).
func measureSession(ctx context.Context, o options, s *session) measurement {
	m := measureVia(ctx, s.dial, measureURLs, o.bestBytes, o.bestTime)
	t0 := time.Now()
	cctx, cancel := context.WithTimeout(ctx, 6*time.Second)
	c, err := s.net.DialContext(cctx, "tcp", "1.1.1.1:443")
	cancel()
	if err != nil {
		logf("%s: latency check failed: %s", s.cand.Label, shortErr(err))
	} else {
		c.Close()
		if d := time.Since(t0); m.rtt == 0 || d < m.rtt {
			m.rtt = d
		}
	}
	return m
}

func kbps(bps float64) string { return fmt.Sprintf("%.0f KB/s", bps/1024) }

// ------------------------------------------------------------------------------- the engine

// engine holds the session in use and its spares; [mu] guards swaps and [rest].
type engine struct {
	o       options
	list    []*prepared
	mu      sync.Mutex
	cur     atomic.Pointer[session]
	rest    []*prepared
	failing bool
	swapped chan struct{}
	// measuring: one speed download at a time (fair comparison, little load on the phone link)
	measuring sync.Mutex
}

// picker runs best-pick rounds for session [s] until it is no longer the current one.
func (e *engine) picker(ctx context.Context, s *session, first time.Duration) {
	if e.o.bestN <= 0 {
		return
	}
	delay := first
	for {
		select {
		case <-time.After(delay):
		case <-ctx.Done():
			return
		case <-s.dead:
			return
		}
		if e.cur.Load() != s {
			return
		}
		e.bestRound(ctx, s)
		if e.cur.Load() != s {
			return
		}
		delay = e.o.bestEvery
	}
}

// bestRound: measure the current server and up to bestN spares; switch when one is clearly faster.
func (e *engine) bestRound(parent context.Context, s *session) {
	ctx, cancel := context.WithTimeout(parent, roundLimit)
	defer cancel()
	e.mu.Lock()
	old := append([]*prepared(nil), e.rest...)
	e.mu.Unlock()
	set := pickProbeSet(old, s.meta.Host, e.o.bestN)
	if len(set) == 0 {
		return
	}
	t0 := time.Now()
	e.measuring.Lock()
	c1 := measureSession(ctx, e.o, s)
	e.measuring.Unlock()
	if ctx.Err() != nil {
		return
	}
	logf("speed check: %s %s, testing %d spare(s)", s.cand.Label, fmtM(c1), len(set))

	locks := map[string]*sync.Mutex{}
	for _, p := range set {
		if locks[net24(p.meta.Host)] == nil {
			locks[net24(p.meta.Host)] = &sync.Mutex{}
		}
	}
	var wg sync.WaitGroup
	var rmu sync.Mutex
	var results []measurement
	var best *session
	var bestM measurement
	for i, p := range set {
		wg.Add(1)
		go func(i int, p *prepared) {
			defer wg.Done()
			select {
			case <-time.After(time.Duration(i) * probeStagger):
			case <-ctx.Done():
				return
			}
			l := locks[net24(p.meta.Host)]
			l.Lock()
			ps, err := dial(ctx, e.o, p)
			if err != nil && strings.Contains(err.Error(), "bad auth") && ctx.Err() == nil {
				// same retry as the connect round: VPN Gate refuses a login for a few seconds sometimes
				select {
				case <-time.After(5 * time.Second):
					ps, err = dial(ctx, e.o, p)
				case <-ctx.Done():
				}
			}
			l.Unlock()
			if err != nil {
				rmu.Lock()
				results = append(results, measurement{p: p, err: err})
				rmu.Unlock()
				return
			}
			e.measuring.Lock()
			m := measurement{p: p, err: ctx.Err()}
			if m.err == nil {
				m = measureSession(ctx, e.o, ps)
				m.p = p
			}
			e.measuring.Unlock()
			rmu.Lock()
			results = append(results, m)
			keep := false
			if m.ok() && (best == nil || m.bps > bestM.bps) {
				if best != nil {
					best.close()
				}
				best, bestM, keep = ps, m, true
			}
			rmu.Unlock()
			if !keep {
				ps.close()
			}
		}(i, p)
	}
	wg.Wait()
	if ctx.Err() != nil {
		if best != nil {
			best.close()
		}
		return
	}
	// second look at the current server (traffic of the user may have slowed the first one)
	e.measuring.Lock()
	c2 := measureSession(ctx, e.o, s)
	e.measuring.Unlock()
	curM := currentSpeed(c1, c2)
	curM.p = findPrepared(e.list, s.cand.ID)

	ranked := rankMeasured(results)
	var failed []*prepared
	for _, m := range results {
		if !m.ok() {
			failed = append(failed, m.p)
			logf("speed check: %s failed: %s", m.p.cand.Label, shortErr(m.err))
		}
	}
	for _, m := range ranked {
		logf("speed check: %s %s", m.p.cand.Label, fmtM(m))
	}
	logf("speed check done in %s: current %s %s", time.Since(t0).Round(time.Second), s.cand.Label, fmtM(curM))

	if best == nil || !shouldSwitch(curM.bps, bestM.bps) {
		if best != nil {
			best.close()
		}
		e.mu.Lock()
		if e.cur.Load() == s && !e.failing {
			e.rest = spareOrder(old, ranked, failed, curM.p)
		}
		e.mu.Unlock()
		if curM.ok() && e.cur.Load() == s {
			logf("speed=%d", int64(curM.bps))
		}
		return
	}
	// switch: new connections to the faster server, open ones finish on the old one
	e.mu.Lock()
	if e.cur.Load() != s || e.failing || s.isDead() || best.isDead() {
		e.mu.Unlock()
		best.close()
		return
	}
	best.took = 0
	ranked2 := append([]measurement{curM}, ranked...)
	ranked2 = rankMeasured(ranked2)
	e.rest = spareOrder(old, ranked2, failed, best.cand.ptr(e.list))
	e.cur.Store(best)
	e.mu.Unlock()
	logf("switching to faster %s (%s vs %s)", best.cand.Label, kbps(bestM.bps), kbps(curM.bps))
	logf("active=%s", best.cand.ID)
	logf("speed=%d", int64(bestM.bps))
	select {
	case e.swapped <- struct{}{}:
	default:
	}
	go drain(s, drainLimit)
}

func fmtM(m measurement) string {
	if !m.ok() {
		if m.err != nil {
			return "failed (" + shortErr(m.err) + ")"
		}
		return "failed"
	}
	return fmt.Sprintf("%s, %d ms", kbps(m.bps), m.rtt.Milliseconds())
}

// ptr: the prepared entry of this candidate in [list].
func (c Candidate) ptr(list []*prepared) *prepared {
	for _, p := range list {
		if p.cand.ID == c.ID {
			return p
		}
	}
	return nil
}

// drain closes a replaced session once its connections are finished (at most after [limit]).
func drain(s *session, limit time.Duration) {
	deadline := time.Now().Add(limit)
	t := time.NewTicker(2 * time.Second)
	defer t.Stop()
	for {
		select {
		case <-s.dead:
			return
		case <-t.C:
		}
		if n := s.conns.Load(); n == 0 || time.Now().After(deadline) {
			logf("closed previous server %s (%d connection(s) open)", s.cand.Label, n)
			s.close()
			return
		}
	}
}
