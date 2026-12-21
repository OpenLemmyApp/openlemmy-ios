#!/usr/bin/env python3
"""Fills the test instances with something to moderate.

On each instance it makes:
  testmod   - moderator of c/modtest; sign in with this one to test moderator tools
  testuser  - an ordinary member who posts, comments and reports in c/modtest
  applicant - a sign-up left waiting for approval, for the admin's applications list
and leaves sign-ups needing approval. The admin account comes from up.sh.

Passwords are random and saved to build/testserver/.env next to the admin's; run up.sh
first. Running this again does nothing to an instance that already has testmod.
The 0.19 instance gets the v3 API, the 1.0 one v4: 1.0's v3 has no site settings.
"""
import json
import os
import secrets
import ssl
import string
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
DATA = os.path.join(ROOT, "build", "testserver")
ENV = os.path.join(DATA, ".env")
CA = os.path.join(DATA, "caddy", "caddy", "pki", "authorities", "local", "root.crt")
CONTEXT = ssl.create_default_context(cafile=CA)


def read_env():
    env = {}
    with open(ENV) as f:
        for line in f:
            key, _, value = line.strip().partition("=")
            if key:
                env[key] = value
    return env


def password(env, key):
    if key not in env:
        env[key] = "".join(secrets.choice(string.ascii_letters + string.digits) for _ in range(20))
        with open(ENV, "a") as f:
            f.write(f"{key}={env[key]}\n")
    return env[key]


# Where v4 moved a v3 path; the request bodies are the same.
V4_PATHS = {
    "user/login": "account/auth/login",
    "user/register": "account/auth/register",
    "user": "person",
}


class Instance:
    def __init__(self, host, version):
        self.base = f"https://{host}/api/{version}/"
        self.version = version

    def call(self, method, path, body=None, token=None):
        if self.version == "v4":
            route, mark, query = path.partition("?")
            path = V4_PATHS.get(route, route) + mark + query
        data = json.dumps(body).encode() if body is not None else None
        request = urllib.request.Request(self.base + path, data=data, method=method)
        request.add_header("Content-Type", "application/json")
        if token:
            request.add_header("Authorization", f"Bearer {token}")
        try:
            with urllib.request.urlopen(request, context=CONTEXT) as response:
                return json.load(response)
        except urllib.error.HTTPError as error:
            raise SystemExit(f"{method} {path}: {error.code} {error.read().decode()[:300]}")

    def login(self, name, secret):
        return self.call("POST", "user/login", {"username_or_email": name, "password": secret})["jwt"]

    def register(self, name, secret, answer=None):
        # 1.0 asks for an answer whenever the site has a question, even with open sign-ups.
        body = {"username": name, "password": secret, "password_verify": secret, "show_nsfw": False,
                "answer": answer or "Test account made by seed.py."}
        return self.call("POST", "user/register", body)


def main():
    if not os.path.exists(ENV):
        sys.exit("Run scripts/testserver/up.sh first.")
    env = read_env()
    for key in ("TESTMOD_PASSWORD", "TESTUSER_PASSWORD", "APPLICANT_PASSWORD"):
        password(env, key)
    seed_instance(Instance("lemmy19.localhost", "v3"), env)
    seed_instance(Instance("lemmy10.localhost", "v4"), env)


# Lemmy's defaults allow a few sign-ups and posts an hour from one address, and every
# request here comes from one address. Ten thousand a second is "no limit" for testing.
KINDS = ("message", "post", "register", "image", "comment", "search")


def unlimited(version):
    if version == "v3":
        return {**{f"rate_limit_{k}": 10000 for k in KINDS},
                **{f"rate_limit_{k}_per_second": 1 for k in KINDS}}
    return {**{f"rate_limit_{k}_max_requests": 10000 for k in KINDS},
            **{f"rate_limit_{k}_interval_seconds": 1 for k in KINDS}}


def seed_instance(lemmy, env):
    host = lemmy.base
    admin = lemmy.login("admin", env["ADMIN_PASSWORD"])
    lemmy.call("PUT", "site", unlimited(lemmy.version), token=admin)
    try:
        lemmy.login("testmod", env["TESTMOD_PASSWORD"])
        print(f"{host}: already seeded")
        return
    except SystemExit:
        pass

    # Open sign-ups long enough to make the two members, then require approval.
    # v4 spells the modes in snake case.
    def mode(name):
        return name if lemmy.version == "v3" else {"Open": "open", "RequireApplication": "require_application"}[name]

    lemmy.call("PUT", "site", {"registration_mode": mode("Open")}, token=admin)
    mod = lemmy.register("testmod", env["TESTMOD_PASSWORD"])["jwt"]
    user = lemmy.register("testuser", env["TESTUSER_PASSWORD"])["jwt"]
    lemmy.call("PUT", "site", {
        "registration_mode": mode("RequireApplication"),
        "application_question": "Test question: why do you want to join? (any answer)",
    }, token=admin)
    # Lemmy 1.0 keeps the site settings in a cache for a second; sign up before it runs
    # out and the applicant is let in as if sign-ups were still open.
    time.sleep(2)
    lemmy.register("applicant", env["APPLICANT_PASSWORD"], answer="Test answer, safe to ignore.")

    community = lemmy.call("POST", "community", {
        "name": "modtest",
        "title": "Moderator test",
        "description": "Made by scripts/testserver/seed.py for testing moderator tools.",
    }, token=mod)["community_view"]["community"]["id"]
    lemmy.call("POST", "community/follow", {"community_id": community, "follow": True}, token=user)

    posts, comments = [], []
    for n in range(1, 4):
        post = lemmy.call("POST", "post", {
            "name": f"Test post {n} by testuser",
            "body": f"Test body {n}. Remove, lock or pin me.",
            "community_id": community,
        }, token=user)["post_view"]["post"]["id"]
        posts.append(post)
        comment = lemmy.call("POST", "comment", {
            "content": f"Test comment on post {n}.",
            "post_id": post,
        }, token=user)["comment_view"]["comment"]["id"]
        comments.append(comment)
        lemmy.call("POST", "comment", {
            "content": f"Test reply on post {n}.",
            "post_id": post,
            "parent_id": comment,
        }, token=mod)
    # Reports need someone other than the author.
    lemmy.call("POST", "post/report", {"post_id": posts[0], "reason": "Test report on a post"}, token=mod)
    lemmy.call("POST", "comment/report", {
        "comment_id": comments[1], "reason": "Test report on a comment",
    }, token=mod)
    lemmy.call("POST", "post", {
        "name": "A post by testmod, for testuser to report",
        "community_id": community,
    }, token=mod)
    admin_reports(lemmy, mod, user, community)
    if lemmy.version == "v4":
        oauth_provider(lemmy, admin)
    print(f"{host}: seeded")


def oauth_provider(lemmy, admin):
    """Sign-in through the fake service in docker-compose.yml. The app opens its page at
    oidc.localhost; Lemmy itself talks to it inside Docker, as oidc:8080."""
    lemmy.call("POST", "oauth_provider", {
        "display_name": "Fake OIDC (test)",
        "issuer": "https://oidc.localhost/default",
        "authorization_endpoint": "https://oidc.localhost/default/authorize",
        "token_endpoint": "http://oidc:8080/default/token",
        "userinfo_endpoint": "http://oidc:8080/default/userinfo",
        "id_claim": "sub",
        "client_id": "openlemmy-test",
        # The fake service takes any secret.
        "client_secret": secrets.token_urlsafe(24),
        "scopes": "openid profile",
        "auto_verify_email": True,
        "account_linking_enabled": False,
        "use_pkce": True,
        "enabled": True,
    }, token=admin)


def admin_reports(lemmy, mod, user, community):
    """Reports that only admins see: a private message, and on 1.0 a whole community."""
    query = urllib.parse.urlencode({"username": "testmod"})
    testmod = lemmy.call("GET", f"user?{query}", token=user)["person_view"]["person"]["id"]
    message = lemmy.call("POST", "private_message", {
        "content": "Test message from testuser. Report me.", "recipient_id": testmod,
    }, token=user)["private_message_view"]["private_message"]["id"]
    lemmy.call("POST", "private_message/report", {
        "private_message_id": message, "reason": "Test report on a private message",
    }, token=mod)
    if lemmy.version == "v4":
        lemmy.call("POST", "community/report", {
            "community_id": community, "reason": "Test report on a community",
        }, token=user)


if __name__ == "__main__":
    main()
