"use strict";
(() => {
  const $ = id => document.getElementById(id);
  const rate = 24000;
  const prompt = {
    en: "On the way home, I stopped by the river and watched the evening light move across the water.",
    zh: "傍晚回家的路上，我在河边停了一会儿，看着夕阳慢慢落到水面上。"
  };
  function level(frames) {
    let power = 0, peak = 0;
    for (const value of frames) { power += value * value; peak = Math.max(peak, Math.abs(value)); }
    const db = 10 * Math.log10(Math.max(1e-8, power / Math.max(1, frames.length)));
    return { db, key: peak >= .998 ? "mic.clip" : db < -43 ? "mic.quiet" : "mic.live" };
  }
  function init(bridge) {
    const { t, state, encodePcmWav, pauseOtherAudio, updateSaveButton } = bridge;
    let recording = null, review = null, test = null, sample = null;
    let tab = false, note = "", testError = false, signature = null;
    const reviewing = $("mic-review"), audition = $("test-player");
    const busy = () => !!(recording || review || test);
    function unload(player) {
      player.pause();
      if (player.src.startsWith("blob:")) URL.revokeObjectURL(player.src);
      player.removeAttribute("src"); player.hidden = true; player.load();
    }
    function release(session) {
      if (!session) return;
      clearTimeout(session.timer);
      session.stream?.getTracks().forEach(track => track.stop());
      session.input?.disconnect(); session.processor?.disconnect();
      if (session.processor) session.processor.port.onmessage = null;
      session.context?.close().catch(() => {});
    }
    function invalidateTest() {
      if (test) {
        const id = test.id;
        test.controller.abort();
        bridge.api("/api/cancel", { method: "POST", json: { request_id: id } }).catch(() => {});
        test = null;
      }
      if (sample) unload(audition);
      testError = false; sample = null; signature = null;
    }
    function render() {
      const draft = state.modal;
      if (!draft) return;
      const value = draft.promptEnhancementApplied ? draft.enhancementPreview?.file : draft.file || draft.voice?.audio_url;
      const transcript = $("reference-text").value.trim();
      const language = $("test-language").value;
      if (signature && (signature.value !== value || signature.transcript !== transcript || language !== signature.language || draft.audioError)) invalidateTest();
      $("test-voice").hidden = !(value && transcript) || !!(tab && (recording || review)) || !!draft.audioError;
      $("test-language").disabled = !!test;
      $("flash-test").disabled = !test && (state.saving || state.stopped || draft.converting || !!draft.transcription ||
        bridge.isBusy() || state.status.state !== "ready" || !!recording || !!review);
      $("flash-test").querySelector("span").textContent = t(test ? "desk.cancel" : "mic.audition");
      $("test-note").textContent = t(testError ? "mic.failed" : test ? "mic.testing" : "mic.testHint");
      $("test-note").classList.toggle("is-error", testError);
      $("mic-file").setAttribute("aria-pressed", String(!tab));
      $("mic-tab").setAttribute("aria-pressed", String(tab));
      $("audio-dropzone").hidden = tab;
      $("microphone-panel").hidden = !tab;
      $("mic-file").disabled = !!(recording || review);
      $("mic-tab").disabled = !!(state.saving || draft.converting || state.enhancementJob);
      $("mic-start").hidden = !!(recording || review);
      $("mic-start").disabled = $("mic-tab").disabled || !!test;
      $("mic-stop").hidden = !recording;
      $("mic-stop").disabled = !!recording?.finishing;
      $("mic-stop").querySelector("span").textContent = t(recording?.processor ? "mic.stop" : "desk.cancel");
      $("mic-device").disabled = $("mic-language").disabled = !!(recording || review);
      $("mic-use").hidden = $("mic-discard").hidden = !review;
      $("mic-use").disabled = !!state.saving || !!draft.converting || !!state.enhancementJob;
      $("mic-prompt").lang = $("mic-language").value;
      $("mic-prompt").textContent = prompt[$("mic-language").value];
      const message = t(note || "mic.hint");
      if ($("mic-note").textContent !== message) $("mic-note").textContent = message;
      $("mic-note").classList.toggle("is-error", ["mic.blocked","mic.clip","mic.short"].includes(note));
    }
    function resetRecording() {
      const old = recording;
      recording = null; release(old);
      if (review) unload(reviewing);
      review = null; note = "";
      $("mic-meter").value = 0; $("mic-level").textContent = "– dB"; $("mic-time").textContent = "0:00";
    }
    function close() { resetRecording(); invalidateTest(); tab = false; }
    function open() {
      close();
      const lang = /[\u3400-\u9fff]/.test($("reference-text").value) || (!state.modal?.voice && document.documentElement.lang.startsWith("zh")) ? "zh" : "en";
      $("test-language").value = $("mic-language").value = lang;
      render();
    }
    async function devices() {
      const select = $("mic-device");
      try {
        const list = (await navigator.mediaDevices.enumerateDevices()).filter(d => d.kind === "audioinput" && d.deviceId && d.deviceId !== "default");
        const previous = select.value;
        select.replaceChildren(new Option(t("mic.default"), ""));
        list.forEach((d, index) => select.add(new Option(d.label || t("mic.device", { index: index + 1 }), d.deviceId)));
        if (list.some(d => d.deviceId === previous)) select.value = previous;
      } catch { /* The default device may still work after a permission prompt. */ }
    }
    function complete(session) {
      if (recording !== session) return;
      recording = null; release(session);
      if (session.length < rate / 2) note = "mic.short";
      else {
        const samples = new Float32Array(session.length);
        let pos = 0;
        for (const chunk of session.chunks) { samples.set(chunk, pos); pos += chunk.length; }
        review = new File([encodePcmWav(samples)], "microphone.wav", { type: "audio/wav" });
        reviewing.src = URL.createObjectURL(review); reviewing.hidden = false;
        note = "mic.review";
      }
      updateSaveButton();
    }
    function stop() {
      const session = recording;
      if (!session || session.finishing) return;
      if (!session.processor) { resetRecording(); updateSaveButton(); return; }
      session.finishing = true;
      session.processor.port.postMessage("stop");
      clearTimeout(session.timer);
      session.timer = setTimeout(() => complete(session), 350);
      render();
    }
    async function start() {
      if (!tab || busy() || $("mic-start").disabled) return;
      pauseOtherAudio(); invalidateTest(); resetRecording();
      const session = recording = { chunks: [], length: 0 };
      note = "mic.wait"; updateSaveButton();
      try {
        const id = $("mic-device").value;
        session.context = new AudioContext({ sampleRate: rate });
        await session.context.resume();
        if (recording !== session) return;
        if (session.context.sampleRate !== rate) throw new Error("Unsupported audio capture rate");
        await session.context.audioWorklet.addModule("/microphone-worklet.js");
        if (recording !== session) return;
        const audio = { channelCount: 1, autoGainControl: false, noiseSuppression: false, echoCancellation: false };
        if (id) audio.deviceId = { exact: id };
        const stream = await navigator.mediaDevices.getUserMedia({ audio, video: false });
        if (recording !== session) { stream.getTracks().forEach(track => track.stop()); return; }
        session.stream = stream; devices();
        session.input = session.context.createMediaStreamSource(stream);
        const node = session.processor = new AudioWorkletNode(session.context, "studio-recorder");
        node.port.onmessage = ({ data }) => {
          if (recording !== session) return;
          const frames = data.frames;
          session.chunks.push(frames); session.length += frames.length;
          const { db, key } = level(frames);
          $("mic-level").textContent = Math.round(db) + " dB";
          $("mic-meter").value = 60 + db;
          $("mic-time").textContent = "0:" + String(Math.floor(session.length / rate)).padStart(2, "0");
          if (key === "mic.clip") session.clippedUntil = session.length + rate;
          if (key === "mic.live") session.spokeUntil = session.length + rate * .6;
          const next = session.clippedUntil > session.length ? "mic.clip" : session.spokeUntil > session.length ? "mic.live" : key;
          if (note !== next) { note = next; render(); }
          if (data.done || session.length >= rate * 30) complete(session);
        };
        stream.getAudioTracks()[0].onended = () => { if (session === recording) stop(); };
        node.onprocessorerror = () => { if (session === recording) stop(); };
        session.input.connect(node); node.connect(session.context.destination);
        session.timer = setTimeout(stop, 30000);
        note = "mic.live"; render();
      } catch {
        if (recording === session) { resetRecording(); note = "mic.blocked"; updateSaveButton(); }
      }
    }
    async function checkVoice() {
      if (test) { invalidateTest(); updateSaveButton(); return; }
      const draft = state.modal;
      if (!draft || $("flash-test").disabled || $("test-voice").hidden) return;
      invalidateTest(); pauseOtherAudio();
      const job = test = { controller: new AbortController(), id: bridge.newRequestId() };
      const value = draft.promptEnhancementApplied ? draft.enhancementPreview?.file : draft.file || draft.voice?.audio_url;
      const transcript = $("reference-text").value.trim(), language = $("test-language").value;
      signature = { value, transcript, language };
      const signal = job.controller.signal;
      updateSaveButton();
      try {
        let file = value;
        if (typeof file === "string") {
          const response = await bridge.authenticatedFetch(bridge.safeAudioUrl(file), { signal });
          if (!response.ok) throw new Error();
          file = await response.blob();
        }
        if (!file || test !== job) return;
        const body = new FormData();
        body.append("audio", file, "reference.wav"); body.append("reference_text", transcript);
        body.append("request_id", job.id); body.append("language", language);
        bridge.scheduleStatusPoll(150);
        const response = await bridge.authenticatedFetch("/api/audition", {
          method: "POST", headers: { "X-WaveGen-Client": "studio" }, body, signal
        });
        if (response.status === 204) return;
        if (!response.ok) throw new Error();
        const pcm = new Int16Array(await response.arrayBuffer());
        if (test !== job || draft !== state.modal) return;
        sample = encodePcmWav(Float32Array.from(pcm, x => x / 32768));
        audition.src = URL.createObjectURL(sample); audition.hidden = false;
        await audition.play().catch(() => {});
      } catch { if (test === job) testError = true; }
      finally {
        if (test === job) { test = null; updateSaveButton(); }
        bridge.scheduleStatusPoll(0);
      }
    }
    $("mic-tab").onclick = () => { tab = true; render(); devices(); };
    $("mic-file").onclick = () => { tab = false; render(); };
    $("mic-start").onclick = start; $("mic-stop").onclick = stop;
    $("mic-language").onchange = render; $("test-language").onchange = render;
    $("mic-discard").onclick = () => { resetRecording(); updateSaveButton(); };
    $("mic-use").onclick = () => {
      const file = review;
      if (!file || $("mic-use").disabled) return;
      $("test-language").value = $("mic-language").value;
      resetRecording(); tab = false; render();
      bridge.chooseAudio(file);
    };
    $("flash-test").onclick = checkVoice;
    document.addEventListener("visibilitychange", () => { if (document.hidden && recording) stop(); });
    window.addEventListener("pagehide", close);
    window.addEventListener("studio-locale-change", () => { render(); if (tab && !recording) devices(); });
    return { open, close, busy, render, stop };
  }
  window.StudioCapture = { init, level };
})();
