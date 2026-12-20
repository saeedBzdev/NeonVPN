// SPDX-License-Identifier: AGPL-3.0-or-later
package main

import (
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

func vpngate(t *testing.T) string {
	b, err := os.ReadFile("testdata/vpngate_tcp443.ovpn")
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

// setLine replaces a directive line (not the same words inside comments).
func setLine(cfg, old, new string) string {
	re := regexp.MustCompile(`(?m)^` + regexp.QuoteMeta(old) + `\r?$`)
	return re.ReplaceAllString(cfg, new)
}

func TestSanitizeVpnGate(t *testing.T) {
	out, m, err := Sanitize(vpngate(t))
	if err != nil {
		t.Fatal(err)
	}
	if m.Proto != "tcp" || m.Host != "219.100.37.176" || m.Port != 443 || m.Cipher != "AES-128-CBC" || m.Auth != "SHA1" {
		t.Fatalf("meta %+v", m)
	}
	for _, want := range []string{"proto tcp\n", "remote 219.100.37.176 443\n", "cipher AES-128-CBC\n", "<ca>", "<cert>", "<key>"} {
		if !strings.Contains(out, want) {
			t.Errorf("missing %q", want)
		}
	}
	if strings.Contains(out, "\r") || strings.Contains(out, "#") {
		t.Error("comments / CR kept")
	}
}

func TestSanitizeDropsDangerous(t *testing.T) {
	evil := "script-security 2\nup /system/bin/sh\ndown \"/bin/rm -rf /\"\nplugin /data/x.so\nroute-up x\n" +
		"management 0.0.0.0 7505\nlog /sdcard/x\nconfig /etc/other.conf\nauth-user-pass /data/secret.txt\n" +
		"setenv FOO bar\nredirect-gateway def1\n" + vpngate(t)
	out, m, err := Sanitize(evil)
	if err != nil {
		t.Fatal(err)
	}
	for _, bad := range []string{"script-security", "up ", "down ", "plugin", "route-up", "management", "log ", "config ", "/data/secret", "setenv", "redirect-gateway"} {
		if strings.Contains(out, bad) {
			t.Errorf("kept %q", bad)
		}
	}
	if !m.UserPass {
		t.Error("auth-user-pass not detected")
	}
	if len(m.Dangerous) < 8 {
		t.Errorf("dangerous: %v", m.Dangerous)
	}
}

func TestSanitizeCipherFallback(t *testing.T) {
	base := strings.Replace(vpngate(t), "cipher AES-128-CBC", "cipher BF-CBC", 1)
	base = strings.Replace(base, "data-ciphers AES-128-CBC", "data-ciphers CHACHA20-POLY1305:AES-256-GCM", 1)
	_, m, err := Sanitize(base)
	if err != nil || m.Cipher != "AES-256-GCM" {
		t.Fatalf("cipher %q err %v", m.Cipher, err)
	}
	none := strings.Replace(strings.Replace(vpngate(t), "cipher AES-128-CBC", "", 1), "data-ciphers AES-128-CBC", "", 1)
	if _, m, _ := Sanitize(none); m.Cipher != "AES-128-CBC" {
		t.Fatalf("default cipher %q", m.Cipher)
	}
}

func TestSanitizeUdpAndRemoteProto(t *testing.T) {
	c := setLine(vpngate(t), "proto tcp", "proto udp")
	c = strings.Replace(c, "remote 219.100.37.176 443", "remote 219.100.37.176 1195", 1)
	_, m, err := Sanitize(c)
	if err != nil || m.Proto != "udp" || m.Port != 1195 {
		t.Fatalf("%+v %v", m, err)
	}
}

func TestSanitizeRejects(t *testing.T) {
	cases := map[string]string{
		"tls-auth": vpngate(t) + "\n<tls-auth>\nxx\n</tls-auth>\n",
		"tap":      setLine(vpngate(t), "dev tun", "dev tap"),
		"noremote": strings.Replace(vpngate(t), "remote 219.100.37.176 443", "", 1),
		"badhost":  strings.Replace(vpngate(t), "remote 219.100.37.176 443", "remote ../../etc 443", 1),
		"ipv6":     strings.Replace(vpngate(t), "remote 219.100.37.176 443", "remote 2001:db8::1 443", 1),
		"badport":  strings.Replace(vpngate(t), "remote 219.100.37.176 443", "remote 1.2.3.4 99999", 1),
		"lzo":      setLine(vpngate(t), "dev tun", "dev tun\ncompress lzo"),
		"unterm":   strings.Replace(vpngate(t), "</key>", "", 1),
	}
	for name, c := range cases {
		if _, _, err := Sanitize(c); err == nil {
			t.Errorf("%s: accepted", name)
		}
	}
}

func TestPrepareMinivpnReadsIt(t *testing.T) {
	dir := t.TempDir()
	p, err := prepare(Candidate{ID: "a", Label: "a", Config: vpngate(t), User: "vpn", Pass: "vpn"}, dir, 0)
	if err != nil {
		t.Fatal(err)
	}
	if p.opts.Remote != "219.100.37.176" || p.opts.Port != "443" || string(p.opts.Proto) != "tcp" || p.opts.Cipher != "AES-128-CBC" {
		t.Fatalf("%+v", p.opts)
	}
	if p.opts.Username != "vpn" || len(p.opts.CA) == 0 || len(p.opts.Cert) == 0 || len(p.opts.Key) == 0 {
		t.Fatal("credentials not loaded")
	}
	if left, _ := filepath.Glob(filepath.Join(dir, "*.conf")); len(left) != 0 {
		t.Fatalf("temp config left: %v", left)
	}
}

func TestLoadCandidates(t *testing.T) {
	dir := t.TempDir()
	f := filepath.Join(dir, "c.json")
	os.WriteFile(f, []byte(`[{"id":"x","label":"JP","config":"remote 1.2.3.4 443"}]`), 0o600)
	c, err := loadCandidates(f)
	if err != nil || len(c) != 1 || c[0].ID != "x" {
		t.Fatalf("%v %v", c, err)
	}
	os.WriteFile(f, []byte(`[]`), 0o600)
	if _, err := loadCandidates(f); err == nil {
		t.Fatal("empty list accepted")
	}
}

func TestPreferFirst(t *testing.T) {
	mk := func(id string) *prepared { return &prepared{cand: Candidate{ID: id}} }
	l := []*prepared{mk("a"), mk("b"), mk("c")}
	got := preferFirst(l, "c")
	if got[0].cand.ID != "c" || got[1].cand.ID != "a" || got[2].cand.ID != "b" || len(got) != 3 {
		t.Fatalf("%v", got)
	}
	if preferFirst(l, "zz")[0].cand.ID != "a" || preferFirst(l, "")[0].cand.ID != "a" {
		t.Fatal("unknown prefer changed order")
	}
}
