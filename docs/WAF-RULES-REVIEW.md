# Cloudflare Custom WAF Rules — Review (2026-08-13)

Status: reviewed against live ruleset (version 13), with two justified changes applied
(ruleset now at version 14). All rules live in the zone `example.com`
(ruleset `<ruleset-id>`, phase `http_request_firewall_custom`).

Context that changed the calculus: as of this date all three apps
(`vaultwarden`, `uptime-kuma`, `arxiv`) and the new `grafana` dashboard are
protected by **Cloudflare Access** (email OTP). WAF is therefore defense-in-depth,
not the primary gate — so blocking rules that would lock out the owner can be
relaxed without weakening security.

---

## Rule 1 — "Block Bot Parasites" (block) — KEEP AS-IS

Expression: empty/whitespace user-agents, puppeteer/phantomjs/selenium/slimerjs/
casperjs/pyppeteer, `cf_use_ob=` cookie abuse, unverified bots outside the
search-engine exemption list, plus an HTTP/1.0–1.1 catch-all for non-browser,
non-exempt clients. Ends with `and not ip.src in {<origin-ip>}`.

Assessment: reasonable scanner suppression. The HTTP/1.1 catch-all is broad, but
with Access in front, legitimate interactive traffic already carries modern
browser UAs. The `acme-challenge`, `uptime-kuma`, and `personal-cloud-gitops/1.0`
exemptions cover our own tooling.

**Verified behavior (2026-08-13, after v14):** the HTTP/1.1 catch-all is the one
remaining rule that 403s non-exempt HTTP/1.1 clients even after the Rule 4 `curl`
clause was removed. Tested from an external egress (CF-RAY FRA):
`googlebot` and `uptime-kuma` UAs → 302 (Access login); a modern browser UA over
HTTP/1.1 and an empty UA → 403. This is intentional scanner suppression: browsers
negotiate HTTP/2/3 and reach the Access gate normally. If you later add external
uptime monitors that use HTTP/1.1 + curl/python UAs against the public domains,
add a UA exemption here (or give them the VM-IP bypass).

**Action: none.**

---

## Rule 2 — "Block AI and Bad Crawlers" (block) — KEEP AS-IS

Expression: AI-crawler UA list (GPTBot, CCBot, ClaudeBot, PerplexityBot, etc.),
`cf.verified_bot_category in {"AI Crawler" "Other"}`, generic crawl/bot UA
heuristics with ASN checks, all with a generous search-engine / preview / lighthouse
exemption list. Ends with `and not ip.src in {<origin-ip>}`.

Assessment: well-scoped; keeps Google/Bing/DDG crawling working while suppressing
AI scraping and generic spiders.

**Action: none.**

---

## Rule 3 — "Block Hackers" (block) — CHANGED (country clause removed)

Original expression (relevant part):
`(cf.waf.credential_check.password_leaked) or (not ip.src.country in {"DE" "CH" "US"}) or (referer spoof list) or (long path/query attack-signature list) and not ip.src in {<origin-ip>}`

Problems found:

1. **Geo-block effectively locks out the owner.** The box and the user's home
   country are <home-country> (`sa-saopaulo-1`). `not ip.src.country in {DE CH US}` blocks
   every visitor outside Germany/Switzerland/USA — the owner's own non-VPN traffic
   included. The "dynamic home IP" observed earlier is actually VPN egress; any
   egress outside those three countries gets a hard 403 before Access ever runs.
2. **Access now provides authentication** for all four apps, so a blanket geo-block
   adds little security while breaking legitimate access from anywhere else
   (travel, phones on foreign carriers, future regions).

Change applied: removed `not ip.src.country in {"DE" "CH" "US"}` from the
expression. All other clauses — password-leak detection, referer-spoof list, and
the full path/query attack-signature list (`*.env*`, `phpmyadmin`, `actuator`,
`id_rsa`, SQLi/XSS patterns, etc.) — are unchanged.

Risk of change: low. Attackers are caught by the remaining signature clauses;
everyone else now reaches the Access gate instead of a hard 403.

**Action: removed the country clause. Justification above.**

---

## Rule 4 — "Block Hackers" (block) — CHANGED (curl UA clause removed)

Original expression (relevant part):
`(http.user_agent contains "aiohttp" or ... "aioquic" or "curl" or "okhttp" or "python-requests" or "python-httpx" or "wget") and not (api./cdn./blocklist hosts) or (path wildcard list *.log *.py *.sh *.yaml *auth.json *conf.* ...) or (query injection patterns ...) and not ip.src in {<origin-ip>}`

Problems found:

1. **`curl` is the standard tool for legitimate automation.** Blocking every
   `curl` user-agent 403s curl-based health checks, cron scripts, CLI debugging,
   and external uptime probes. Attackers trivially spoof a browser UA, so this
   clause costs us more than it protects.
2. Same argument, weaker, applies to `wget` — but wget is rarely used by
   legitimate services, so it stays.

Change applied: removed only the `http.user_agent contains "curl"` clause.
`aiohttp`, `aioquic`, `okhttp`, `python-requests`, `python-httpx`, and `wget`
remain blocked, as do all path/query signature clauses (`*.log`, `*.py`, `*.sh`,
`*.yaml`, `php.ini`, traversal/`%00`/SQLi patterns, etc.).

Risk of change: negligible. Botnets don't identify with a real curl UA; legitimate
tooling no longer gets 403'd.

**Action: removed the `curl` UA clause. Justification above.**

---

## Rule 5 — "Deprecated browsers, etc." (managed_challenge) — KEEP AS-IS

Expression: `http://` referers, PHP/WP paths, Windows NT 5.x, Android 8, old
Chrome (30–122), old Firefox (45–76), MSIE/Trident, etc. → **managed_challenge**
(not block). Notably this rule has no VM-IP exemption — it doesn't need one
because a challenge, not a 403, is returned; our own tooling UAs (curl was the
only one in scope) are unaffected after the Rule 4 change.

Assessment: appropriate and non-destructive; old browsers get a one-click
challenge. Keep.

**Action: none.**

---

## Summary table

| # | Name | Action | Justification |
|---|------|--------|---------------|
| 1 | Block Bot Parasites | keep | Reasonable scanner suppression; exemptions cover own tooling |
| 2 | Block AI and Bad Crawlers | keep | Well-scoped; keeps legit search engines |
| 3 | Block Hackers | **removed country clause** | Geo-block locked out the owner (BR); Access now provides auth; signature clauses retained |
| 4 | Block Hackers | **removed curl UA clause** | Blocking `curl` broke legit automation; attackers spoof UAs anyway |
| 5 | Deprecated browsers | keep | Managed challenge is proportionate |

## How to re-apply / roll back

Ruleset is managed via the Cloudflare API (see
`references/cloudflare-waf-custom-rules.md` ):

```
GET  /zones/{zone}/rulesets/{ruleset_id}
PUT  /zones/{zone}/rulesets/{ruleset_id}   # full rules array; version bumps automatically
```

To roll back: re-insert `not ip.src.country in {"DE" "CH" "US"}` into rule 3 and
`or http.user_agent contains "curl"` into rule 4's UA list, then PUT.

Note: the VM-IP exemption `and not ip.src in {<origin-ip>}` is appended to
rules 1–4 (rule 5 exempts by design). If the home IP changes again, re-run
`scripts/sync-home-ip.sh` (it also handles the Security List) and remember the WAF
exemption IP must be updated separately if the VM IP ever changes.
