#!/usr/bin/env python3
"""Grafana alert webhook -> Discord embed relay.

Receives the Grafana (Alertmanager-compatible) webhook payload, renders each
alert as a Discord embed with severity colors and link buttons, and posts it
to the Discord webhook given in DISCORD_WEBHOOK_URL.
"""
import json
import os
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

DISCORD_URL = os.environ.get("DISCORD_WEBHOOK_URL", "").strip()
PORT = int(os.environ.get("PORT", "8000"))
SITE = os.environ.get("SITE_NAME", "Grafana")
FOOTER = os.environ.get("EMBED_FOOTER", "Grafana • dhzdhd.dev")

SEVERITY_STYLE = {
    "critical": (0xE5484D, "🔥"),
    "warning": (0xF5A623, "⚠️"),
    "info": (0x3B82F6, "ℹ️"),
}
RESOLVED_STYLE = (0x2FBF71, "✅")
DEFAULT_STYLE = (0x9CA3AF, "🔔")

SKIP_LABELS = {"alertname", "severity", "grafana_folder", "__alert_rule_uid__"}
SKIP_ANNOTATIONS = {"summary", "description"}

BUTTON_SOURCES = (
    ("Open Grafana", "dashboardURL"),
    ("Open panel", "panelURL"),
    ("Alert rule", "ruleURL"),
    ("Silence", "silenceURL"),
)


def truncate(text, limit):
    text = str(text or "")
    return text if len(text) <= limit else text[: limit - 1] + "…"


def format_value(value):
    if isinstance(value, float):
        return f"{value:.2f}".rstrip("0").rstrip(".")
    return str(value)


def build_embed(alert):
    labels = alert.get("labels") or {}
    annotations = alert.get("annotations") or {}
    resolved = (alert.get("status") or "firing").lower() == "resolved"
    severity = (labels.get("severity") or "").lower()

    color, emoji = SEVERITY_STYLE.get(severity, DEFAULT_STYLE)
    if resolved:
        color, emoji = RESOLVED_STYLE

    title = f"{emoji} {labels.get('alertname', 'Alert')}"
    if resolved:
        title += " (resolved)"

    description = "\n".join(
        part for part in (annotations.get("summary"), annotations.get("description")) if part
    )

    fields = []
    if severity:
        fields.append({"name": "Severity", "value": severity.capitalize(), "inline": True})
    if labels.get("grafana_folder"):
        fields.append({"name": "Folder", "value": labels["grafana_folder"], "inline": True})
    values = alert.get("values") or {}
    if values:
        rendered = ", ".join(f"`{key}` = {format_value(val)}" for key, val in values.items())
        fields.append({"name": "Value", "value": truncate(rendered, 1024), "inline": True})
    for key, val in labels.items():
        if key not in SKIP_LABELS:
            fields.append({"name": key, "value": truncate(val, 1024), "inline": True})
    for key, val in annotations.items():
        if key not in SKIP_ANNOTATIONS:
            fields.append({"name": key, "value": truncate(val, 1024), "inline": True})

    embed = {
        "title": truncate(title, 256),
        "color": color,
        "footer": {"text": FOOTER},
        "fields": fields[:25],
    }
    if description:
        embed["description"] = truncate(description, 4096)

    link = (
        alert.get("dashboardURL")
        or alert.get("panelURL")
        or alert.get("ruleURL")
        or alert.get("generatorURL")
    )
    if link:
        embed["url"] = link
    if alert.get("startsAt"):
        embed["timestamp"] = alert["startsAt"]
    return embed


def build_components(alerts):
    buttons, seen = [], set()
    for label, key in BUTTON_SOURCES:
        for alert in alerts:
            url = alert.get(key)
            if url and url not in seen:
                seen.add(url)
                buttons.append({"type": 2, "style": 5, "label": label, "url": url})
                break
    if not buttons:
        return None
    return [{"type": 1, "components": buttons[:5]}]


def build_message(payload):
    alerts = payload.get("alerts") or []
    if not alerts:
        # Plain test payload without alert entries
        text = payload.get("message") or payload.get("title")
        if not text:
            return {}
        return {"embeds": [{
            "title": truncate(text, 256),
            "color": DEFAULT_STYLE[0],
            "footer": {"text": FOOTER},
        }]}

    message = {"embeds": [build_embed(alert) for alert in alerts[:10]]}
    components = build_components(alerts)
    if components:
        message["components"] = components
    return message


def post_discord(payload):
    data = json.dumps(payload).encode()
    req = urllib.request.Request(
        DISCORD_URL,
        data=data,
        headers={"Content-Type": "application/json", "User-Agent": "grafana-discord-relay/1.0"},
    )
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            resp.read()
            return resp.status
    except urllib.error.HTTPError as exc:
        body = exc.read().decode(errors="replace")
        print(f"discord error {exc.code}: {body[:500]}", flush=True)
        if exc.code == 400 and "components" in payload:
            # Webhook rejected the buttons; retry without them
            return post_discord({k: v for k, v in payload.items() if k != "components"})
        raise


class Handler(BaseHTTPRequestHandler):
    server_version = "AlertRelay/1.0"

    def _reply(self, code, body):
        data = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/health":
            self._reply(200, {"status": "ok"})
        else:
            self._reply(404, {"error": "not found"})

    def do_POST(self):
        if self.path != "/grafana":
            return self._reply(404, {"error": "not found"})
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length)
        try:
            payload = json.loads(raw or b"{}")
        except json.JSONDecodeError:
            return self._reply(400, {"error": "invalid json"})
        message = build_message(payload)
        if not message:
            return self._reply(400, {"error": "nothing to send"})
        try:
            post_discord(message)
        except Exception as exc:  # noqa: BLE001 - report any delivery failure
            print(f"relay failure: {exc}", flush=True)
            return self._reply(502, {"error": "discord delivery failed"})
        return self._reply(200, {"status": "ok"})

    def log_message(self, fmt, *args):
        print(f"{self.address_string()} {fmt % args}", flush=True)


def main():
    if not DISCORD_URL:
        raise SystemExit("DISCORD_WEBHOOK_URL is required")
    server = ThreadingHTTPServer(("0.0.0.0", PORT), Handler)
    print(f"alert relay listening on :{PORT}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
