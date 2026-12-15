"""Extra end-to-end checks. Run only on a disposable Studio with all packs."""
import argparse
import concurrent.futures
import hashlib
import http.cookiejar
import json
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--url", required=True)
    parser.add_argument("--disposable", action="store_true", required=True)
    args = parser.parse_args()
    base = args.url.rstrip("/")
    address = urllib.parse.urlsplit(base)
    assert address.scheme == "http" and address.hostname == "127.0.0.1" and not address.username
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}),
                                         urllib.request.HTTPCookieProcessor(http.cookiejar.CookieJar()))
    with opener.open(base + "/", timeout=15) as page:
        assert page.status == 200

    def call(path, body=None, codes=(200,)):
        data = None if body is None else json.dumps(body).encode()
        req = urllib.request.Request(base + "/api/" + path, data, headers={
            "Content-Type": "application/json", "X-WaveGen-Client": "studio"})
        try:
            reply = opener.open(req, timeout=180)
        except urllib.error.HTTPError as err:
            reply = err
        with reply:
            payload = reply.read()
            assert reply.code in codes, (path, reply.code, payload[:150])
            if len(codes) > 1:
                return reply.code, payload
            if "json" in reply.headers.get("Content-Type", ""):
                return json.loads(payload)
            return payload

    def loaded(status):
        return {m["id"] for m in [*status["models"], status["enhancement"]] if m["loaded"]}

    initial = call("status")
    assert initial["state"] == "ready" and initial["application"] == "WaveGen Studio"
    assert initial["enhancement"]["available"] and all(m["available"] for m in initial["models"])
    voices = {v["name"]: v for v in call("voices")["voices"]}
    short = "It was raining when we left the library, but the walk home was lovely."
    long = " ".join([short, "My brother was carrying a blue umbrella, and I had forgotten my coat.",
                     "A family of ducks had made themselves at home under the bridge.",
                     "We stopped for a moment and listened to the water rushing over the stones."] * 2)

    def job(voice="Iris", text=short, model="flash", **kw):
        return dict(model_id=model, text=text, seed=23, voice_id=voices[voice]["id"],
                    voice_revision=voices[voice]["revision"], request_id=uuid.uuid4().hex, **kw)

    call("generate", {**job(), "voice_revision": "bad"}, (409,))
    call("packs", {"pack": "flash", "operation": "remove"}, (400,))
    call("memory", {"policy": "bogus"}, (400,))
    original_policy = initial["memory"]["policy"]
    try:
        call("memory", {"policy": "performance"})
        result = call("generate", job())
        call("generate", job("Cairn"))
        repeat = call("generate", job())
        assert repeat["prompt_cache_hit"]
        assert call("audio/outputs/" + result["id"]) == call("audio/outputs/" + repeat["id"])
        print("Verified voice revision guard and A/B/A prompt cache hit.", flush=True)

        # Rotate five voices through the four-entry prompt cache and return
        # to the evicted entry. Rebuilding its features must give the same WAV.
        for voice in ("Mira", "Kai", "Rowan", "Cairn"):
            call("generate", job(voice))
        rebuilt = call("generate", job())
        assert not rebuilt["prompt_cache_hit"]
        assert call("audio/outputs/" + result["id"]) == call("audio/outputs/" + rebuilt["id"])
        with concurrent.futures.ThreadPoolExecutor(1) as pool:
            payload = job(text=long, preview=True)
            request = payload["request_id"]
            parts = []
            render = pool.submit(call, "generate", payload)
            started = time.monotonic()
            while time.monotonic() - started < 120:
                status, chunk = call(f"preview/{request}/{len(parts)}", codes=(200, 204, 410))
                if status == 410:
                    if parts or render.done():
                        break
                    time.sleep(.025)
                elif status == 200:
                    if not parts:
                        print(f"First section after {time.monotonic()-started:.3f}s, "
                              f"still rendering: {not render.done()}", flush=True)
                        call(f"preview/{request}/0", codes=(409,))
                    parts.append(chunk)
            item = render.result()
            assert len(parts) == item["segment_count"] > 1
            wav = call("audio/outputs/" + item["id"])
            assert b"".join(parts) == wav[44:]
            review = call("waveform/outputs/" + item["id"])["review"]
            assert all(0 <= m["start"] < m["end"] <= item["duration_seconds"] for m in review["markers"])
            print("Preview PCM matches WAV for", len(parts), "sections.", hashlib.sha256(wav).hexdigest(), flush=True)
            preview_only = job(text=long, preview=True)
            request = preview_only["request_id"]
            second = pool.submit(call, "generate", preview_only)
            for _ in range(200):
                if call("status")["request_id"] == request or second.done():
                    break
                time.sleep(.025)
            call(f"preview/{request}/stop", {})
            call(f"preview/{request}/0", codes=(410,))
            assert call("audio/outputs/" + second.result()["id"]) == wav
            payload = job(text=long, model="vspec", preview=True)
            request = payload["request_id"]
            render = pool.submit(call, "generate", payload)
            for _ in range(200):
                if call("status")["request_id"] == request:
                    break
                time.sleep(.025)
            call("memory", {"release": True}, (409,))
            call("shutdown", {}, (409,))
            call("generate", job(), (409,))
            assert call("cancel", {"request_id": request})["cancelled"]
            assert render.result()["cancelled"]
            call(f"preview/{request}/0", codes=(410,))
        print("Verified exclusive GPU use, preview cleanup and cancellation.", flush=True)

        assert not loaded(call("memory", {"release": True, "policy": "balanced"}))
        call("memory", {"policy": "low"})
        cold = call("generate", job())
        assert loaded(call("status")) == {"flash"}
        assert call("audio/outputs/" + cold["id"]) == call("audio/outputs/" + result["id"])
        call("generate", job(model="vspec"))
        assert loaded(call("status")) == {"vspec"}
        enhanced = call("generate", job(enhance_output=True))
        assert enhanced["enhanced"] and enhanced["raw_result"]["model_id"] == "flash"
        assert loaded(call("status")) == {"reuse"}
        call("generate", job())
        assert loaded(call("status")) == {"flash"}
        print("Verified manual release, reload parity and Flash / V-Spec / RE-USE swaps.", flush=True)
    finally:
        call("memory", {"policy": original_policy})


if __name__ == "__main__":
    main()
