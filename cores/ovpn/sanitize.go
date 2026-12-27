// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Sanitising of OpenVPN client configs taken from public lists (VPN Gate and mirrors). A config is
// treated as data: only an allow-list of client directives survives, everything that could run a
// program, read a local file or change routes on the device (up/down/script-security/plugin/
// route-up/ipchange/learn-address/tls-verify/auth-user-pass-verify/client-connect/management/
// log/status/writepid/cd/chroot/config/...) is dropped. The Dart side (lib/core/openvpn.dart)
// applies the same rules before it writes candidates; this is the second line of defence.
package main

import (
	"errors"
	"fmt"
	"net"
	"strconv"
	"strings"
)

// Supported by minivpn v0.0.7.
var supportedCiphers = []string{"AES-128-CBC", "AES-192-CBC", "AES-256-CBC", "AES-128-GCM", "AES-192-GCM", "AES-256-GCM"}
var supportedAuth = []string{"SHA1", "SHA256", "SHA512"}

// Directives kept (with their arguments checked below). Anything else is dropped.
var allowed = map[string]bool{
	"client": true, "dev": true, "proto": true, "remote": true, "cipher": true, "data-ciphers": true,
	"data-ciphers-fallback": true, "ncp-ciphers": true, "auth": true, "resolv-retry": true, "nobind": true,
	"persist-key": true, "persist-tun": true, "verb": true, "auth-user-pass": true, "comp-lzo": true,
	"compress": true, "tls-version-max": true, "remote-cert-tls": true, "tls-client": true,
	"key-direction": true, "auth-nocache": true, "mute-replay-warnings": true, // "float" removed: server may redirect client to an attacker IP
}

// Inline blocks kept. tls-auth / tls-crypt are not supported by minivpn: such a config is rejected.
var inlineKept = map[string]bool{"ca": true, "cert": true, "key": true}
var inlineRejected = map[string]bool{"tls-auth": true, "tls-crypt": true, "tls-crypt-v2": true, "pkcs12": true}

// Directives that are dangerous; listed so the sanitiser can report them (they are dropped anyway).
var dangerous = map[string]bool{
	"up": true, "down": true, "script-security": true, "plugin": true, "route-up": true, "route-pre-down": true,
	"ipchange": true, "learn-address": true, "tls-verify": true, "auth-user-pass-verify": true,
	"client-connect": true, "client-disconnect": true, "management": true, "log": true, "log-append": true,
	"status": true, "writepid": true, "cd": true, "chroot": true, "config": true, "daemon": true,
	"setenv": true, "setenv-safe": true, "iproute": true, "ifconfig": true, "route": true, "dhcp-option": true,
	"redirect-gateway": true, "http-proxy": true, "socks-proxy": true, "tmp-dir": true, "user": true, "group": true,
	"down-pre": true, "up-delay": true, "up-restart": true, "dev-node": true, "lladdr": true, "pull-filter": true,
	"askpass": true, "crl-verify": true, "capath": true, "extra-certs": true, "tls-export-cert": true,
}

// Meta is what the sanitiser learnt about a config.
type Meta struct {
	Proto    string // tcp | udp
	Host     string
	Port     int
	Cipher   string // chosen cipher (data-ciphers fallback applied)
	Auth     string
	UserPass bool // the config asks for auth-user-pass
	Dropped  []string
	// Dangerous directives that were removed (subset of Dropped).
	Dangerous []string
}

var errUnsupported = errors.New("unsupported config")

func has(list []string, v string) bool {
	for _, x := range list {
		if x == v {
			return true
		}
	}
	return false
}

// Sanitize returns a minimal client config minivpn can read, and its metadata.
func Sanitize(text string) (string, Meta, error) {
	var m Meta
	var out []string
	var blocks []string
	var cipher, dataCiphers, fallback string
	inBlock := ""
	var blockBuf []string
	text = strings.ReplaceAll(text, "\r", "")
	for _, raw := range strings.Split(text, "\n") {
		line := strings.TrimSpace(raw)
		if inBlock != "" {
			if strings.EqualFold(line, "</"+inBlock+">") {
				if inlineKept[inBlock] {
					blocks = append(blocks, "<"+inBlock+">\n"+strings.Join(blockBuf, "\n")+"\n</"+inBlock+">")
				}
				inBlock, blockBuf = "", nil
				continue
			}
			if inlineKept[inBlock] && line != "" {
				blockBuf = append(blockBuf, line)
			}
			continue
		}
		if line == "" || line[0] == '#' || line[0] == ';' {
			continue
		}
		if strings.HasPrefix(line, "<") && strings.HasSuffix(line, ">") && !strings.HasPrefix(line, "</") {
			tag := strings.ToLower(strings.Trim(line, "<>"))
			if inlineRejected[tag] {
				return "", m, fmt.Errorf("%w: <%s>", errUnsupported, tag)
			}
			inBlock = tag
			if !inlineKept[tag] {
				m.Dropped = append(m.Dropped, "<"+tag+">")
			}
			continue
		}
		f := strings.Fields(line)
		key := strings.ToLower(strings.TrimPrefix(f[0], "--"))
		args := f[1:]
		if !allowed[key] {
			m.Dropped = append(m.Dropped, key)
			if dangerous[key] {
				m.Dangerous = append(m.Dangerous, key)
			}
			continue
		}
		switch key {
		case "dev":
			if len(args) < 1 || !strings.HasPrefix(strings.ToLower(args[0]), "tun") {
				return "", m, fmt.Errorf("%w: dev %s", errUnsupported, strings.Join(args, " "))
			}
		case "proto":
			if len(args) < 1 {
				return "", m, fmt.Errorf("%w: proto", errUnsupported)
			}
			switch strings.ToLower(args[0]) {
			case "tcp", "tcp-client", "tcp4", "tcp4-client":
				m.Proto = "tcp"
			case "udp", "udp4":
				m.Proto = "udp"
			default:
				return "", m, fmt.Errorf("%w: proto %s", errUnsupported, args[0])
			}
		case "remote":
			if m.Host != "" || len(args) < 1 {
				continue // first remote only
			}
			m.Host = args[0]
			m.Port = 1194
			if len(args) >= 2 {
				p, err := strconv.Atoi(args[1])
				if err != nil || p < 1 || p > 65535 {
					return "", m, fmt.Errorf("%w: remote port", errUnsupported)
				}
				m.Port = p
			}
			if len(args) >= 3 {
				switch strings.ToLower(args[2]) {
				case "tcp", "tcp-client", "tcp4":
					m.Proto = "tcp"
				case "udp", "udp4":
					m.Proto = "udp"
				}
			}
		case "cipher":
			if len(args) > 0 {
				cipher = strings.ToUpper(args[0])
			}
		case "data-ciphers", "ncp-ciphers":
			if len(args) > 0 {
				dataCiphers = strings.ToUpper(args[0])
			}
		case "data-ciphers-fallback":
			if len(args) > 0 {
				fallback = strings.ToUpper(args[0])
			}
		case "auth":
			if len(args) > 0 {
				a := strings.ToUpper(args[0])
				if a == "SHA" {
					a = "SHA1"
				}
				if !has(supportedAuth, a) {
					return "", m, fmt.Errorf("%w: auth %s", errUnsupported, a)
				}
				m.Auth = a
			}
		case "auth-user-pass":
			// A credentials file would be read from the device: never kept, the user/password are
			// passed separately (vpn/vpn for VPN Gate).
			m.UserPass = true
		case "comp-lzo":
			if len(args) == 0 || strings.ToLower(args[0]) != "no" {
				m.Dropped = append(m.Dropped, "comp-lzo")
			} else {
				out = append(out, "comp-lzo no")
			}
		case "compress":
			if len(args) == 0 || strings.ToLower(args[0]) == "stub" {
				out = append(out, strings.TrimSpace("compress "+strings.Join(args, " ")))
			} else {
				return "", m, fmt.Errorf("%w: compress %s", errUnsupported, args[0])
			}
		}
	}
	if inBlock != "" {
		return "", m, fmt.Errorf("%w: unterminated <%s>", errUnsupported, inBlock)
	}
	if m.Host == "" {
		return "", m, fmt.Errorf("%w: no remote", errUnsupported)
	}
	if !validHost(m.Host) {
		return "", m, fmt.Errorf("%w: bad remote host", errUnsupported)
	}
	if m.Proto == "" {
		m.Proto = "udp" // OpenVPN's default
	}
	// Cipher: the configured one if supported, else the first supported data-cipher, else the
	// fallback, else AES-128-CBC (what VPN Gate / SoftEther servers use).
	switch {
	case has(supportedCiphers, cipher):
		m.Cipher = cipher
	default:
		for _, c := range strings.Split(dataCiphers, ":") {
			if has(supportedCiphers, c) {
				m.Cipher = c
				break
			}
		}
		if m.Cipher == "" && has(supportedCiphers, fallback) {
			m.Cipher = fallback
		}
		if m.Cipher == "" {
			m.Cipher = "AES-128-CBC"
		}
	}
	if m.Auth == "" {
		m.Auth = "SHA1"
	}
	// ("client" / "dev tun" are implied: minivpn is a tun client only.)
	head := []string{
		"proto " + m.Proto,
		"remote " + m.Host + " " + strconv.Itoa(m.Port),
		"cipher " + m.Cipher,
		"auth " + m.Auth,
	}
	if len(blocks) < 3 && !(len(blocks) >= 1 && m.UserPass) {
		return "", m, fmt.Errorf("%w: missing ca/cert/key", errUnsupported)
	}
	all := append(head, out...)
	all = append(all, blocks...)
	return strings.Join(all, "\n") + "\n", m, nil
}

// validHost: an IPv4 address or a DNS name (no spaces, no path tricks).
func validHost(h string) bool {
	if ip := net.ParseIP(h); ip != nil {
		return ip.To4() != nil
	}
	if len(h) > 253 || !strings.Contains(h, ".") {
		return false
	}
	for _, c := range h {
		if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '-' || c == '.') {
			return false
		}
	}
	return true
}
