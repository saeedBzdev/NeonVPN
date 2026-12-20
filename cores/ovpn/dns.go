// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Name lookups through the tunnel (v2.1.0 build 14).
//
// netstack's own resolver asks one DNS server at a time and waits 5 s for a lost UDP answer, with
// no cache, so on a lossy link every connection to a host name could stall for 5-10 s. This one
// asks 1.1.1.1 and 8.8.8.8 at once, repeats the question every 700 ms until an answer arrives, and
// keeps answers for their TTL (30 s .. 10 min) per session. netstack's resolver stays the fallback.
package main

import (
	"context"
	"errors"
	"math/rand/v2"
	"net"
	"net/netip"
	"strings"
	"sync"
	"time"

	"golang.org/x/net/dns/dnsmessage"
)

var tunnelDNS = []netip.AddrPort{
	netip.MustParseAddrPort("1.1.1.1:53"),
	netip.MustParseAddrPort("8.8.8.8:53"),
}

const (
	dnsResend = 700 * time.Millisecond
	dnsLimit  = 6 * time.Second
	dnsMinTTL = 30 * time.Second
	dnsMaxTTL = 10 * time.Minute
)

type dnsEntry struct {
	addrs []netip.Addr
	exp   time.Time
}

type dnsCache struct {
	mu sync.Mutex
	m  map[string]dnsEntry
}

func (c *dnsCache) get(host string) []netip.Addr {
	c.mu.Lock()
	defer c.mu.Unlock()
	if e, ok := c.m[host]; ok && time.Now().Before(e.exp) {
		return e.addrs
	}
	return nil
}

func (c *dnsCache) put(host string, addrs []netip.Addr, ttl time.Duration) {
	ttl = min(max(ttl, dnsMinTTL), dnsMaxTTL)
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.m == nil {
		c.m = map[string]dnsEntry{}
	}
	if len(c.m) > 512 {
		c.m = map[string]dnsEntry{}
	}
	c.m[host] = dnsEntry{addrs: addrs, exp: time.Now().Add(ttl)}
}

type udpDialer func(server netip.AddrPort) (net.Conn, error)

// lookup4: IPv4 addresses of [host] from [servers] (asked at once, question repeated every
// [dnsResend] until an answer comes or [dnsLimit] / ctx ends).
func lookup4(ctx context.Context, dial udpDialer, servers []netip.AddrPort, host string) ([]netip.Addr, time.Duration, error) {
	name, err := dnsmessage.NewName(strings.TrimSuffix(host, ".") + ".")
	if err != nil {
		return nil, 0, err
	}
	id := uint16(rand.Uint32())
	q, err := (&dnsmessage.Message{
		Header:    dnsmessage.Header{ID: id, RecursionDesired: true},
		Questions: []dnsmessage.Question{{Name: name, Type: dnsmessage.TypeA, Class: dnsmessage.ClassINET}},
	}).Pack()
	if err != nil {
		return nil, 0, err
	}
	ctx, cancel := context.WithTimeout(ctx, dnsLimit)
	defer cancel()
	type answer struct {
		addrs []netip.Addr
		ttl   time.Duration
		err   error
	}
	answers := make(chan answer, len(servers))
	var conns []net.Conn
	defer func() {
		for _, c := range conns {
			c.Close()
		}
	}()
	for _, srv := range servers {
		c, err := dial(srv)
		if err != nil {
			continue
		}
		conns = append(conns, c)
		go func(c net.Conn) {
			buf := make([]byte, 1500)
			for {
				n, err := c.Read(buf)
				if err != nil {
					return
				}
				a, ttl, err := parseA(buf[:n], id, name)
				if err == errDNSIgnore {
					continue
				}
				select {
				case answers <- answer{a, ttl, err}:
				default:
				}
				return
			}
		}(c)
	}
	if len(conns) == 0 {
		return nil, 0, errors.New("dns: no server reachable")
	}
	t := time.NewTicker(dnsResend)
	defer t.Stop()
	var last error = errors.New("dns: no answer")
	got := 0
	for {
		for _, c := range conns {
			_, _ = c.Write(q)
		}
		select {
		case a := <-answers:
			if a.err == nil {
				return a.addrs, a.ttl, nil
			}
			last = a.err
			got++
			if got >= len(conns) {
				return nil, 0, last
			}
		case <-t.C:
		case <-ctx.Done():
			return nil, 0, last
		}
	}
}

var errDNSIgnore = errors.New("dns: not our answer")

// parseA: the A records of a DNS answer to question [id]/[name] (CNAME chains are followed by the
// server; the records are taken as given).
func parseA(b []byte, id uint16, name dnsmessage.Name) ([]netip.Addr, time.Duration, error) {
	var p dnsmessage.Parser
	h, err := p.Start(b)
	if err != nil || h.ID != id || !h.Response {
		return nil, 0, errDNSIgnore
	}
	qs, err := p.AllQuestions()
	if err != nil || len(qs) != 1 || !strings.EqualFold(qs[0].Name.String(), name.String()) {
		return nil, 0, errDNSIgnore
	}
	if h.RCode != dnsmessage.RCodeSuccess {
		return nil, 0, errors.New("dns: " + h.RCode.String())
	}
	var out []netip.Addr
	ttl := dnsMaxTTL
	for {
		rh, err := p.AnswerHeader()
		if err == dnsmessage.ErrSectionDone {
			break
		}
		if err != nil {
			return nil, 0, err
		}
		if rh.Type != dnsmessage.TypeA {
			if err := p.SkipAnswer(); err != nil {
				return nil, 0, err
			}
			continue
		}
		r, err := p.AResource()
		if err != nil {
			return nil, 0, err
		}
		out = append(out, netip.AddrFrom4(r.A))
		if d := time.Duration(rh.TTL) * time.Second; d < ttl {
			ttl = d
		}
	}
	if len(out) == 0 {
		return nil, 0, errors.New("dns: no address")
	}
	return out, ttl, nil
}

// dial: TCP through the session; host names are resolved with [lookup4] (cached), netstack's own
// resolver is the fallback.
func (s *session) dial(ctx context.Context, network, address string) (net.Conn, error) {
	host, port, err := net.SplitHostPort(address)
	if err != nil || network != "tcp" {
		return s.net.DialContext(ctx, network, address)
	}
	if _, err := netip.ParseAddr(host); err == nil {
		return s.net.DialContext(ctx, network, address)
	}
	addrs := s.dns.get(host)
	if addrs == nil {
		a, ttl, err := lookup4(ctx, func(srv netip.AddrPort) (net.Conn, error) {
			c, err := s.net.DialUDPAddrPort(netip.AddrPort{}, srv)
			if err != nil {
				return nil, err
			}
			return c, nil
		}, tunnelDNS, host)
		if err != nil {
			if ctx.Err() != nil {
				return nil, err
			}
			return s.net.DialContext(ctx, network, address)
		}
		s.dns.put(host, a, ttl)
		addrs = a
	}
	var last error
	for i, a := range addrs {
		if i >= 2 {
			break
		}
		c, err := s.net.DialContext(ctx, network, net.JoinHostPort(a.String(), port))
		if err == nil {
			return c, nil
		}
		last = err
		if ctx.Err() != nil {
			break
		}
	}
	return nil, last
}
