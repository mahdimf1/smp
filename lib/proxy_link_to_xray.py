#!/usr/bin/env python3
"""Convert a share link (vless/vmess/trojan/ss) into an Xray outbound object (JSON on stdout)."""
from __future__ import annotations

import base64
import json
import sys
import urllib.parse


def b64decode_pad(data: str) -> bytes:
    data = data.strip().replace("-", "+").replace("_", "/")
    pad = (-len(data)) % 4
    return base64.b64decode(data + ("=" * pad))


def stream_settings(query: dict, network: str | None = None, default_host: str = "") -> dict:
    net = (network or query.get("type") or query.get("network") or "tcp").lower()
    security = (query.get("security") or query.get("tls") or "none").lower()
    if security in ("", "none", "0"):
        security = "none"
    ss: dict = {"network": net}
    if net == "ws":
        ws: dict = {"path": query.get("path") or "/"}
        host = query.get("host") or query.get("sni") or default_host or ""
        if host:
            ws["headers"] = {"Host": host}
        ss["wsSettings"] = ws
    elif net == "grpc":
        ss["grpcSettings"] = {"serviceName": query.get("serviceName") or query.get("path") or ""}
    elif net == "h2" or net == "http":
        ss["network"] = "h2"
        ss["httpSettings"] = {
            "path": query.get("path") or "/",
            "host": [h for h in (query.get("host") or default_host or "").split(",") if h],
        }
    if security == "tls":
        tls: dict = {
            "serverName": query.get("sni") or query.get("host") or query.get("peer") or default_host or "",
            "allowInsecure": query.get("allowInsecure", "0") in ("1", "true", "True"),
        }
        fp = query.get("fp") or query.get("fingerprint")
        if fp:
            tls["fingerprint"] = fp
        alpn = query.get("alpn")
        if alpn:
            tls["alpn"] = [a.strip() for a in alpn.split(",") if a.strip()]
        ss["security"] = "tls"
        ss["tlsSettings"] = tls
    elif security == "reality":
        reality = {
            "serverName": query.get("sni") or default_host or "",
            "fingerprint": query.get("fp") or "chrome",
            "publicKey": query.get("pbk") or "",
            "shortId": query.get("sid") or "",
            "spiderX": query.get("spx") or "",
        }
        ss["security"] = "reality"
        ss["realitySettings"] = reality
    else:
        ss["security"] = "none"
    return ss


def _default_security(q: dict, port: int) -> str:
    """Infer TLS only when the link clearly asks for it."""
    if "security" in q:
        return q["security"]
    if "tls" in q:
        return q["tls"]
    if q.get("sni") or q.get("fp") or q.get("alpn") or q.get("pbk"):
        return "tls"
    if int(port) == 443 and (q.get("type") or q.get("network") or "tcp").lower() == "tcp":
        return "tls"
    return "none"


def parse_vless(uri: str) -> dict:
    u = urllib.parse.urlparse(uri)
    uuid = urllib.parse.unquote(u.username or "")
    host = u.hostname or ""
    port = u.port or 443
    q = {k: v[0] for k, v in urllib.parse.parse_qs(u.query).items()}
    q["security"] = _default_security(q, int(port))
    outbound = {
        "tag": "proxy",
        "protocol": "vless",
        "settings": {
            "vnext": [
                {
                    "address": host,
                    "port": int(port),
                    "users": [
                        {
                            "id": uuid,
                            "encryption": q.get("encryption") or "none",
                            "flow": q.get("flow") or "",
                        }
                    ],
                }
            ]
        },
        "streamSettings": stream_settings(q, default_host=host),
    }
    return outbound


def parse_trojan(uri: str) -> dict:
    u = urllib.parse.urlparse(uri)
    password = urllib.parse.unquote(u.password or u.username or "")
    host = u.hostname or ""
    port = u.port or 443
    q = {k: v[0] for k, v in urllib.parse.parse_qs(u.query).items()}
    q["security"] = _default_security(q, int(port))
    return {
        "tag": "proxy",
        "protocol": "trojan",
        "settings": {
            "servers": [{"address": host, "port": int(port), "password": password}]
        },
        "streamSettings": stream_settings(q, default_host=host),
    }


def parse_vmess(uri: str) -> dict:
    raw = uri[len("vmess://") :]
    raw = urllib.parse.unquote(raw)
    try:
        data = json.loads(b64decode_pad(raw).decode("utf-8", errors="replace"))
    except Exception as exc:  # noqa: BLE001
        raise SystemExit(f"invalid vmess link: {exc}") from exc
    host = data.get("add") or data.get("host") or ""
    port = int(data.get("port") or 443)
    uuid = data.get("id") or ""
    aid = int(data.get("aid") or data.get("alterId") or 0)
    net = data.get("net") or "tcp"
    q = {
        "type": net,
        "path": data.get("path") or "/",
        "host": data.get("host") or data.get("sni") or "",
        "sni": data.get("sni") or data.get("host") or "",
        "security": "tls" if str(data.get("tls") or "").lower() in ("tls", "1", "true") else "none",
        "fp": data.get("fp") or "",
        "alpn": data.get("alpn") or "",
        "serviceName": data.get("path") or "",
    }
    return {
        "tag": "proxy",
        "protocol": "vmess",
        "settings": {
            "vnext": [
                {
                    "address": host,
                    "port": port,
                    "users": [{"id": uuid, "alterId": aid, "security": data.get("scy") or "auto"}],
                }
            ]
        },
        "streamSettings": stream_settings(q, network=net, default_host=host),
    }


def parse_ss(uri: str) -> dict:
    # ss://method:password@host:port  OR  ss://base64@host:port  OR ss://base64#name
    body = uri[len("ss://") :]
    body = body.split("#", 1)[0]
    method = password = host = ""
    port = 8388
    if "@" in body:
        userinfo, hostpart = body.rsplit("@", 1)
        userinfo = urllib.parse.unquote(userinfo)
        try:
            userinfo = b64decode_pad(userinfo).decode()
        except Exception:
            pass
        if ":" in userinfo:
            method, password = userinfo.split(":", 1)
        hostport = hostpart
        if hostport.startswith("["):
            # [ipv6]:port
            host, port_s = hostport.rsplit("]:", 1)
            host = host[1:]
            port = int(port_s)
        else:
            host, port_s = hostport.rsplit(":", 1)
            port = int(port_s)
    else:
        decoded = b64decode_pad(urllib.parse.unquote(body)).decode()
        # method:password@host:port
        userinfo, hostpart = decoded.rsplit("@", 1)
        method, password = userinfo.split(":", 1)
        host, port_s = hostpart.rsplit(":", 1)
        port = int(port_s)
    return {
        "tag": "proxy",
        "protocol": "shadowsocks",
        "settings": {
            "servers": [
                {
                    "address": host,
                    "port": int(port),
                    "method": method,
                    "password": password,
                }
            ]
        },
    }


def parse_link(link: str) -> dict:
    link = link.strip()
    lower = link.lower()
    if lower.startswith("vless://"):
        return parse_vless(link)
    if lower.startswith("vmess://"):
        return parse_vmess(link)
    if lower.startswith("trojan://"):
        return parse_trojan(link)
    if lower.startswith("ss://"):
        return parse_ss(link)
    raise SystemExit("unsupported link (need vless:// vmess:// trojan:// ss://)")


def build_config(outbound: dict) -> dict:
    return {
        "log": {"loglevel": "warning"},
        "inbounds": [
            {
                "tag": "socks-in",
                "listen": "0.0.0.0",
                "port": 10808,
                "protocol": "socks",
                "settings": {"udp": True, "auth": "noauth"},
                "sniffing": {"enabled": True, "destOverride": ["http", "tls"]},
            },
            {
                "tag": "http-in",
                "listen": "0.0.0.0",
                "port": 10809,
                "protocol": "http",
                "settings": {},
                "sniffing": {"enabled": True, "destOverride": ["http", "tls"]},
            },
        ],
        "outbounds": [
            outbound,
            {"tag": "direct", "protocol": "freedom"},
            {"tag": "block", "protocol": "blackhole"},
        ],
        "routing": {
            "domainStrategy": "AsIs",
            "rules": [
                {"type": "field", "inboundTag": ["socks-in", "http-in"], "outboundTag": "proxy"}
            ],
        },
    }


def main() -> None:
    if len(sys.argv) < 2:
        print("usage: proxy_link_to_xray.py <share-link>", file=sys.stderr)
        sys.exit(2)
    link = sys.argv[1]
    outbound = parse_link(link)
    cfg = build_config(outbound)
    json.dump(cfg, sys.stdout, indent=2)
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
