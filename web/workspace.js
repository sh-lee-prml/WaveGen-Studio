"use strict";
(() => {
  const validId = value => /^[a-f0-9]{32}$/.test(value || "");
  const clamp = (n, min, max) => Math.min(max, Math.max(min, n));
  const tagList = value => [...new Set(String(value || "").split(/[,，、]/).map(s => s.trim().slice(0, 24)).filter(Boolean))].slice(0,6);
  const delay = ms => new Promise(resolve => setTimeout(resolve, ms));
  const frames = entry => (entry?.segments || []).reduce((sum, part) => sum + (+part.frames || 0), 0);
  function estimate(plan, history) {
    if (!frames(plan)) return null;
    const rates = history.filter(item => item.model_id === plan.model_id && !item.enhanced &&
      !item.edit && frames(item) && item.synthesis_seconds > 0).slice(0, 9)
      .map(item => item.synthesis_seconds / frames(item)).sort((a, b) => a - b);
    if (rates.length < 2) return null;
    const median = (rates[Math.floor(rates.length / 2)] + rates[Math.floor((rates.length - 1) / 2)]) / 2;
    return Math.max(.1, median * frames(plan)).toFixed(1);
  }
  function restorable(job) {
    const d = job?.draft;
    return d && validId(job.id) && validId(d.voice_id) && /^[a-f0-9]{64}$/.test(job.revision) &&
      typeof d.text === "string" && d.text.length <= 5000 && typeof job.name === "string" &&
      ["flash", "vspec"].includes(d.model_id) && Number.isInteger(d.seed) &&
      ["pending","running","interrupted","done","cancelled","failed"].includes(job.status);
  }

  // Only this tab dispatches its queue. Persist the request ID and transition
  // before posting. A page reload reconciles running jobs with native history,
  // never silently submitting a second render.
  function createQueue(b, selectTab, openResult) {
    const { $, t, setText, state, escapeHtml: esc } = b;
    let storage = "", jobs = [], paused = false, dispatching = false, scheduled = false, previous = "";
    function persist() {
      if (!storage) return;
      try { sessionStorage.setItem(storage, JSON.stringify({ jobs, paused })); }
      catch { b.showToast(t("queue.unsaved"), true); }
    }
    function restore() {
      const key = state.status.data_key;
      if (!key || storage === "wavegen.queue." + key || dispatching) return;
      storage = "wavegen.queue." + key;
      let value;
      try { value = JSON.parse(sessionStorage.getItem(storage)); } catch {}
      jobs = Array.isArray(value?.jobs) ? value.jobs.filter(restorable).slice(0, 24) : [];
      const reload = performance.getEntriesByType?.("navigation")?.[0]?.type === "reload";
      paused = !!value?.paused || (jobs.some(job => job.status === "pending") && !reload);
      previous = "";
    }
    function reconcile() {
      if (dispatching || state.recovering || state.historyLoading || !state.connected) return;
      for (const job of jobs) {
        if (job.status !== "running" && job.status !== "interrupted") continue;
        if (job.requestId === state.status.request_id) continue;
        const found = state.history.filter(item => item.request_id === job.requestId);
        const item = found.find(v => v.enhanced) || found[0];
        if (item) {
          job.result = item.id; job.status = "done";
          if (job.draft.enhance_output && !item.enhanced) job.note = "queue.raw";
          persist();
        } else if (job.status === "running") {
          job.status = "interrupted"; paused = true; persist();
        }
      }
    }
    function render() {
      const count = jobs.filter(job => ["pending","running"].includes(job.status)).length;
      setText("queue-count", count); setText("collapsed-count", count);
      $("collapsed-count").hidden = !count || $("toggle-right").getAttribute("aria-expanded") === "true";
      setText("queue-pause", t(paused ? "queue.resume" : "queue.pause"));
      $("queue-pause").disabled = !count && !paused;
      $("queue-clear").disabled = !jobs.some(job => ["cancelled","done"].includes(job.status));
      // Keep current work visible even when earlier results fill the panel.
      const ordered = [
        ...jobs.filter(job => job.status === "running"),
        ...jobs.filter(job => job.status === "pending"),
        ...jobs.filter(job => !["running", "pending"].includes(job.status)).reverse()
      ];
      const markup = ordered.map(job => {
        const action = (name, key, disabled = false) => `<button type="button" class="text-button" data-action="${name}" ${disabled ? "disabled" : ""}>${esc(t(key))}</button>`;
        const running = job.status === "running";
        const stop = running && state.request?.id === job.requestId;
        const badge = t("queue." + job.status);
        const note = job.note === "queue.changed" || job.note === "queue.raw" ? t(job.note) : job.error;
        const details = [job.name, b.modelName(job.draft.model_id), b.formatDuration(job.duration), t("composer.seedChip", { seed: job.draft.seed })].join(" · ");
        return `<li data-id="${job.id}" data-state="${job.status}"><div class="job-name"><b>${esc(job.name)}</b><span>${esc(badge)}</span></div>
          <p title="${esc(job.draft.text)}">${esc(job.draft.text.slice(0, 110))}</p><small title="${esc(details)}">${esc(details.slice(job.name.length + 3))}</small>
          ${note ? '<small class="job-error">' + esc(String(note)) + '</small>' : ""}
          <div class="job-actions">${stop ? action("cancel", "cancel.action", $("cancel-generation").disabled) : ""}
          ${["failed", "cancelled", "interrupted"].includes(job.status) && job.note !== "queue.changed" ? action("retry", "queue.retry") : ""}
          ${job.status === "done" && validId(job.result) ? action("play", "queue.listen") : ""}
          ${!running ? action("remove", "queue.remove") : ""}</div></li>`;
      }).join("") || `<li class="empty-jobs">${esc(t("queue.empty"))}</li>`;
      if (previous !== markup) { $("queue-list").innerHTML = markup; previous = markup; }
    }
    function ready() {
      return storage && !paused && !dispatching && !b.isBusy() && !state.statusPending && !state.voicesLoading &&
        !state.voicesError && !state.stopped && !state.shuttingDown && state.connected && state.status.state === "ready" &&
        !state.modal && !document.querySelector("dialog[open]") && !jobs.some(j => j.status === "running") &&
        jobs.some(job => job.status === "pending");
    }
    async function dispatch() {
      scheduled = false;
      if (!ready()) return;
      const job = jobs.find(j => j.status === "pending");
      const voice = state.voices.find(v => v.id === job.draft.voice_id);
      const issue = b.modelIssue(job.draft.model_id) || (job.draft.enhance_output && !state.status.enhancement?.available ? t("enhance.unavailable") : "");
      if (!voice || voice.revision !== job.revision || issue) {
        job.status = "failed";
        if (!voice || voice.revision !== job.revision) job.note = "queue.changed";
        else job.error = issue;
        persist(); sync(); return;
      }
      dispatching = true;
      job.requestId = b.newRequestId(); job.status = "running";
      persist(); render();
      try {
        const result = await b.generate(job);
        Object.assign(job, result || { status: "interrupted" });
        if (job.status === "interrupted") paused = true;
      } catch { job.status = "interrupted"; paused = true; }
      finally { dispatching = false; persist(); sync(); }
    }
    function sync() {
      restore(); reconcile(); render();
      const voice = b.selectedVoice();
      $("queue-add").disabled = !storage || !state.connected || state.stopped || !voice?.revision ||
        state.plan.state !== "ready" || !!b.modelIssue() || !!b.enhancementIssue();
      if (!scheduled && ready()) { scheduled = true; setTimeout(dispatch, 75); }
    }
    $("queue-add").onclick = () => {
      if (jobs.length >= 24) { b.showToast(t("queue.limit"), true); selectTab("queue"); return; }
      const snapshot = b.snapshotJob();
      if (!snapshot?.revision) return;
      jobs.push({ ...snapshot, id: b.newRequestId(), status: "pending" });
      selectTab("queue"); persist(); sync();
      b.showToast(t("queue.added"));
    };
    $("queue-pause").onclick = () => { paused = !paused; persist(); sync(); };
    $("queue-clear").onclick = () => { jobs = jobs.filter(job => !["done","cancelled"].includes(job.status)); persist(); sync(); };
    $("queue-list").onclick = event => {
      const button = event.target.closest("[data-action]");
      if (!button) return;
      const job = jobs.find(value => value.id === button.closest("li")?.dataset.id);
      if (!job) return;
      const action = button.dataset.action;
      if (job.status === "running") {
        if (action === "cancel" && state.request?.id === job.requestId) b.cancelGeneration();
        return;
      }
      if (action === "remove") jobs = jobs.filter(value => value !== job);
      if (action === "retry") { job.status = "pending"; delete job.error; delete job.note; delete job.requestId; }
      if (action === "play") openResult(job.result);
      persist(); sync();
    };
    return { sync };
  }

  function sectionPlayer(b) {
    const { $, t, setText } = b;
    let stream = null;
    $("listen-during").checked = b.readStorage("wavegen.listen", "off") === "on";
    $("listen-during").onchange = () => {
      b.writeStorage("wavegen.listen", $("listen-during").checked ? "on" : "off");
      if (!$("listen-during").checked) stop();
    };
    function stop() {
      const previous = stream;
      stream = null;
      if (previous) {
        previous.abort.abort();
        previous.context.close().catch(() => {});
        if (!previous.buffered) {
          b.api("/api/preview/" + previous.id + "/stop", { method: "POST", keepalive: true }).catch(() => {});
        }
      }
      $("listen-stop").hidden = true; setText("listen-state", "");
    }
    function paint() {
      if (stream?.index) setText("listen-state", t("desk.playing", { index: stream.index }));
    }
    async function receive(job) {
      const { context, sections, id } = job;
      let next = 0;
      await context.resume();
      await delay(100);
      for (let i = 0; i < sections && job === stream;) {
        // Limit decoded audio ahead of playback. The service also bounds unread PCM.
        if (next > context.currentTime + 45) { await delay(350); continue; }
        const response = await b.authenticatedFetch("/api/preview/" + id + "/" + i, { signal: job.abort.signal });
        if (response.status === 204) continue;
        if (response.status === 410 && !i && !job.finished && job.misses++ < 20) { await delay(100); continue; }
        if (response.status !== 200) throw new Error("No preview");
        const pcm = new Int16Array(await response.arrayBuffer());
        if (job !== stream) return;
        const buffer = context.createBuffer(1, pcm.length, 24000), data = buffer.getChannelData(0);
        for (let j = 0; j < pcm.length; j++) data[j] = pcm[j] / 32768;
        const player = context.createBufferSource();
        player.buffer = buffer; player.connect(context.destination);
        const number = ++i;
        job.buffered = number === sections;
        if (number === 1) { job.index = 1; paint(); }
        player.onended = () => {
          player.disconnect();
          if (job !== stream) return;
          if (number === sections) stop();
          else { job.index = number + 1; paint(); }
        };
        next = Math.max(context.currentTime + .025, next);
        player.start(next);
        next += buffer.duration;
      }
    }
    function listen(id, snapshot) {
      stop();
      if (!$("listen-during").checked || !(snapshot.sections > 1) || b.selectedVoice()?.character_effect) return false;
      b.pauseOtherAudio();
      try {
        const job = stream = { context: new AudioContext({ sampleRate: 24000 }), id,
          sections: snapshot.sections, abort: new AbortController(), misses: 0 };
        $("listen-stop").hidden = false;
        receive(job).catch(() => { if (stream === job) { stop(); b.showToast(t("desk.streamError")); } });
        return true;
      } catch { b.showToast(t("desk.streamError")); return false; }
    }
    $("listen-stop").onclick = stop;
    window.addEventListener("pagehide", stop);
    document.addEventListener("play", event => { if (event.target.tagName === "AUDIO") stop(); }, true);
    return { listen, paint, stop, finishListening(id, success) {
      if (stream?.id !== id) return;
      if (success) stream.finished = true; else stop();
    } };
  }

  function modelManager(b) {
    const { $, api, t, state, setText, escapeHtml: esc } = b;
    const dialog = $("model-dialog");
    const packs = {
      flash: ["WaveGen-Flash", "CC BY-NC 4.0"],
      vspec: ["WaveGen V-Spec", "1.04 GiB · CC BY-NC 4.0"],
      reuse: ["RE-USE", "34.6 MiB · OpenMDW-1.1"],
      transcription: ["Cohere Transcribe 2 Nano", "520 MiB · Apache-2.0"]
    };
    let running = false, confirm = "", lastMarkup = "", notice = "", error = "", requested = null, actionPath = "";
    const packStatus = id => id === "transcription" ? { available: state.status.transcription_available, loaded: state.status.transcription_loaded }
      : id === "reuse" ? state.status.enhancement : state.status.models?.find(m => m.id === id);
    function paint() {
      const s = state.status, managed = !!s.managed_install;
      $("install-asr").hidden = !managed || !!s.transcription_available;
      $("vspec-install").hidden = !managed || !!packStatus("vspec")?.available;
      $("reuse-install").hidden = !managed || !!packStatus("reuse")?.available;
      if (!dialog.open) return;
      const memory = s.memory || {}, job = s.pack_job;
      const busy = running || b.isBusy() || s.state !== "ready" || state.stopped;
      $("gpu-policy").value = requested || memory.policy || "performance";
      $("gpu-policy").disabled = busy || !!confirm;
      $("gpu-release").disabled = busy || !!confirm || !["flash","vspec","reuse"].some(id => packStatus(id)?.loaded);
      setText("gpu-hint", t("packs." + $("gpu-policy").value + "Hint"));
      const meter = $("gpu-meter");
      meter.hidden = !memory.total_bytes;
      if (memory.total_bytes) {
        const used = memory.total_bytes - memory.free_bytes;
        meter.value = used / memory.total_bytes;
        setText("gpu-usage", t("packs.meter", { used: (used / 2**30).toFixed(1), total: (memory.total_bytes / 2**30).toFixed(1) }));
      } else setText("gpu-usage", "");
      const markup = Object.entries(packs).map(([id, [name, detail]]) => {
        const info = packStatus(id), action = info?.available ? "remove" : "install";
        return `<div class="pack-row" data-pack="${id}">
          <div><strong>${name}</strong><small>${esc(t("packs." + id))}</small><small>${detail}</small></div>
          <span class="pack-status" data-loaded="${!!info?.loaded}">${esc(t(info?.loaded ? "packs.loaded" : info?.available ? "packs.installed" : "packs.missing"))}</span>
          ${id === "flash" ? '<span class="required-model">' + esc(t("packs.required")) + '</span>' :
            `<button class="button button-outline" type="button" data-pack-action="${action}" ${busy || !managed || confirm ? "disabled" : ""}>${esc(t("packs." + action))}</button>`}
        </div>`;
      }).join("");
      if (markup !== lastMarkup) { $("pack-list").innerHTML = markup; lastMarkup = markup; }
      $("pack-confirm").hidden = !confirm;
      $("pack-remove").disabled = busy;
      if (confirm) setText("pack-question", t("packs.ask", { name: packs[confirm][0] }));
      $("pack-operation").hidden = !job && !(running && actionPath === "/api/packs");
      if (job || running) {
        const phase = job?.stage || "preparing", download = phase === "downloading";
        setText("pack-phase", [job ? packs[job.pack]?.[0] : "", t("packs." + phase), download ? job.percent + "%" : ""].filter(Boolean).join(" · "));
        if (download) $("pack-progress").value = job.percent;
        else $("pack-progress").removeAttribute("value");
        $("pack-cancel").hidden = !job?.can_cancel;
      }
      $("pack-error").hidden = !error;
      setText("pack-error", error ? t(error) : "");
      setText("pack-notice", t(!managed ? "packs.managed" : busy && !running && !job ? "packs.busy" : notice || "packs.downloadHint"));
    }
    function open() {
      error = notice = confirm = "";
      if (!dialog.open) dialog.showModal();
      paint();
    }
    async function run(path, json) {
      if (running || b.isBusy() || state.status.state !== "ready") return;
      actionPath = path; running = true; confirm = error = notice = "";
      requested = json.policy || null;
      b.updateGenerateButton();
      b.scheduleStatusPoll(125);
      try {
        const result = await api(path, { method: "POST", json });
        if (path === "/api/memory") {
          if (json.release) notice = "packs.freed";
        } else {
          notice = result.cancelled ? "cancel.done" : "packs.done";
          if (json.operation === "remove") {
            if (json.pack === "vspec" && state.modelId === "vspec") state.modelId = "flash";
            if (json.pack === "reuse") $("enhance-output").checked = false;
            b.onDraftChanged();
          }
        }
      } catch (e) {
        error = /modified|unrecognized/i.test(e.message) ? "packs.protected" :
          e.status === 422 ? "packs.integrity" : e.status === 409 ? "packs.busy" : "packs.error";
      } finally {
        await b.refreshStatus();
        running = false; requested = null;
        if (!dialog.open && (notice || error)) b.showToast(t(error || notice), !!error);
        b.updateGenerateButton(); b.scheduleStatusPoll(100);
      }
    }
    $("packs-open").onclick = open;
    for (const [button, id] of [["install-asr","transcription"],["vspec-install","vspec"],["reuse-install","reuse"]]) {
      $(button).onclick = () => {
        open();
        const row = $("pack-list").querySelector('[data-pack="' + id + '"]');
        row?.querySelector("button")?.focus(); row?.scrollIntoView({ block: "nearest" });
      };
    }
    $("pack-list").onclick = event => {
      const button = event.target.closest("button[data-pack-action]");
      if (!button || button.disabled) return;
      const pack = button.closest("[data-pack]").dataset.pack;
      if (button.dataset.packAction === "install") run("/api/packs", { pack, operation: "install" });
      else { confirm = pack; paint(); $("pack-back").focus(); }
    };
    $("pack-back").onclick = () => { confirm = ""; paint(); };
    $("pack-remove").onclick = () => { if (confirm) run("/api/packs", { pack: confirm, operation: "remove" }); };
    $("pack-cancel").onclick = async () => {
      const id = state.status.pack_job?.id;
      if (id) {
        try { await api("/api/packs/cancel", { method: "POST", json: { id } }); }
        catch { /* Verification may have finished between the status poll and this click. */ }
        await b.refreshStatus();
      }
    };
    $("gpu-policy").onchange = event => run("/api/memory", { policy: event.target.value });
    $("gpu-release").onclick = () => run("/api/memory", { release: true });
    return { paint, busy: () => running };
  }

  function init(b) {
    const { $, t, state, setText, escapeHtml: esc } = b;
    const root = $("studio-workspace");
    const phone = matchMedia("(max-width: 800px)");
    const stacked = matchMedia("(max-width: 1080px)");
    let filter = "all", libraryKey = "", library = {}, tagging = "";
    let activeReview = null;
    function syncLibrary() {
      const key = state.status.data_key;
      $("voice-filters").hidden = state.showingTrash;
      $("edit-tags").disabled = !b.selectedVoice() || !key;
      if (!key || libraryKey === "wavegen.library." + key) return;
      libraryKey = "wavegen.library." + key;
      try { library = JSON.parse(b.readStorage(libraryKey, "{}")); } catch { library = {}; }
      if (!library || typeof library !== "object" || Array.isArray(library)) library = {};
      queueMicrotask(() => b.renderVoices());
    }
    function updateVoice(id, fields) {
      if (!validId(id) || !libraryKey) return;
      library[id] = { ...library[id], ...fields };
      b.writeStorage(libraryKey, JSON.stringify(library));
    }
    function remember(id) { updateVoice(id, { used: Date.now() }); }
    function tags(id) { return tagList(library[id]?.tags).join(" · "); }
    function voices(query) {
      const list = state.voices.filter(v => [v.name, v.description, v.source?.speaker, tags(v.id)]
        .some(value => typeof value === "string" && value.toLowerCase().includes(query)));
      if (filter === "stars") return list.filter(v => library[v.id]?.star);
      if (filter === "recent") {
        const recent = new Map();
        for (const item of state.history) if (!recent.has(item.voice_id)) recent.set(item.voice_id, Date.parse(item.created_at) || 1);
        const used = v => Math.max(Number(library[v.id]?.used) || 0, recent.get(v.id) || 0);
        return list.filter(used).sort((a, b) => used(b) - used(a));
      }
      return list;
    }
    function starButton(voice) {
      const on = !!library[voice.id]?.star;
      const name = esc(t(on ? "desk.unfavorite" : "desk.favorite", { name: voice.name }));
      return `<button type="button" class="voice-star icon-button" data-star="${esc(voice.id)}" title="${name}" aria-label="${name}" aria-pressed="${on}">
        <svg viewBox="0 0 24 24" width="17" height="17" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round" fill="${on ? "currentColor" : "none"}" aria-hidden="true">
          <path d="m12 3 2.9 5.8 6.5.9-4.7 4.6 1.1 6.4-5.8-3-5.8 3 1.1-6.4-4.7-4.6 6.5-.9z"/>
        </svg></button>`;
    }
    function setFilter(value) {
      filter = value;
      for (const button of $("voice-filters").querySelectorAll("button"))
        button.setAttribute("aria-pressed", String(button.dataset.filter === value));
      b.renderVoices();
    }
    $("voice-filters").onclick = event => {
      const button = event.target.closest("[data-filter]");
      if (button) setFilter(button.dataset.filter);
    };
    $("voice-list").addEventListener("click", event => {
      const star = event.target.closest("[data-star]");
      if (!star || !validId(star.dataset.star)) return;
      const id = star.dataset.star;
      updateVoice(id, { star: !library[id]?.star });
      b.renderVoices();
      (root.querySelector('[data-star="' + id + '"]') || $("voice-filters").querySelector('[aria-pressed="true"]'))?.focus({ preventScroll: true });
    });
    $("edit-tags").onclick = () => {
      const voice = b.selectedVoice();
      if (!voice) return;
      tagging = voice.id; setText("tag-name", voice.name);
      $("tag-input").value = tagList(library[tagging]?.tags).join(", ");
      $("tag-dialog").showModal(); $("tag-input").focus();
    };
    $("tag-form").onsubmit = event => {
      event.preventDefault();
      updateVoice(tagging, { tags: tagList($("tag-input").value) });
      $("tag-dialog").close(); b.renderVoices();
    };
    for (const button of document.querySelectorAll("[data-close]")) button.onclick = () => button.closest("dialog").close();

    function layout() {
      for (const side of ["left","right"]) {
        const hidden = root.dataset[side] === "hidden";
        $("toggle-" + side).setAttribute("aria-expanded", String(side === "left" && phone.matches ? root.dataset.library === "open" : !hidden));
      }
    }
    function setPanel(side, hidden, keep = true) {
      root.dataset[side] = hidden ? "hidden" : "shown";
      if (keep) b.writeStorage("wavegen.panel." + side, root.dataset[side]);
      layout();
    }
    function showLibrary() {
      setFilter("all");
      if (!phone.matches) setPanel("left", false);
      root.dataset.library = "open"; layout();
    }
    for (const side of ["left","right"]) {
      const left = side === "left", grip = $("resize-" + side);
      const key = "wavegen.width." + side;
      let drag = null;
      function size(px, persist = false) {
        const min = left ? 222 : 270, max = left ? 365 : 408;
        const width = Math.round(clamp(px, min, max));
        root.style.setProperty("--" + side + "-width", width + "px");
        grip.setAttribute("aria-valuemin", min); grip.setAttribute("aria-valuemax", max);
        grip.setAttribute("aria-valuenow", width);
        if (persist) b.writeStorage(key, width);
      }
      function initial() { size(Number(b.readStorage(key, 0)) || (left ? 264 : 306)); }
      initial();
      setPanel(side, b.readStorage("wavegen.panel." + side, "") === "hidden", false);
      $("toggle-" + side).onclick = () => {
        if (phone.matches && left) { $("change-voice").click(); return; }
        setPanel(side, root.dataset[side] !== "hidden");
        if (!left && root.dataset.right === "shown" && stacked.matches) $("studio-inspector").scrollIntoView({ block: "nearest" });
        queue.sync();
      };
      grip.onpointerdown = e => {
        if (e.button !== 0) return;
        drag = { start: e.clientX, width: grip.parentElement.offsetWidth };
        grip.setPointerCapture(e.pointerId); e.preventDefault();
      };
      grip.onpointermove = e => {
        if (drag) size(drag.width + (left ? 1 : -1) * (e.clientX - drag.start));
      };
      grip.onlostpointercapture = () => { if (drag) size(+grip.getAttribute("aria-valuenow"), true); drag = null; };
      grip.ondblclick = () => { b.writeStorage(key, "0"); initial(); };
      grip.onkeydown = event => {
        if (!["ArrowLeft","ArrowRight"].includes(event.key)) return;
        event.preventDefault();
        size(grip.parentElement.offsetWidth + (left === (event.key === "ArrowRight") ? 12 : -12), true);
      };
    }
    phone.addEventListener("change", layout);
    $("library-back").addEventListener("click", layout);
    function selectTab(page) {
      setPanel("right", false);
      for (const name of ["settings","queue"]) {
        $("inspector-" + name).setAttribute("aria-pressed", String(name === page));
        $(name + "-page").hidden = name !== page;
      }
      if (stacked.matches) $("studio-inspector").scrollIntoView({ block: "nearest" });
    }
    $("inspector-settings").onclick = () => selectTab("settings");
    $("inspector-queue").onclick = () => selectTab("queue");

    async function openResult(id) {
      if (!validId(id)) return;
      if (!state.history.some(item => item.id === id)) {
        try {
          const page = await b.api("/api/history?limit=5&q=" + id);
          const entry = page.items?.find(item => item.id === id);
          if (!entry) return b.showToast(t("history.loadError"), true);
          state.history.push(entry);
        } catch { b.showToast(t("history.loadError"), true); return; }
      }
      b.showWorkspace("create"); state.activeResultId = id; b.renderResults();
      const player = $("generated-player");
      if (!player) return;
      b.pauseOtherAudio(player);
      $("current-output").focus({ preventScroll: true });
      $("current-output").scrollIntoView({ block: "nearest" });
      try { await player.play(); } catch { b.showToast(t("studio.playError"), true); }
    }
    $("recent-takes").onclick = e => {
      const id = e.target.closest("[data-take]")?.dataset.take;
      if (id) openResult(id);
    };
    function recent() {
      const takes = $("recent-takes");
      const btns = state.history.slice(0, 5).map((item, index) => {
        const label = t("desk.take", { name: item.voice_name, model: b.modelName(item.model_id), time: b.formatDuration(item.duration_seconds) });
        return `<button type="button" data-take="${esc(item.id)}" aria-pressed="${state.activeResultId === item.id}" title="${esc(label + "\n" + item.text)}">
          <span><i>${index + 1}</i> ${esc(item.voice_name || "")}</span><small>${esc(b.modelName(item.model_id))} · ${b.playbackTime(item.duration_seconds)}</small>
        </button>`;
      }).join("");
      takes.hidden = !btns; takes.innerHTML = btns;
    }
    function review(active, data, player) {
      const checks = $("review-checks"), wave = $("result-waveform");
      if (!checks || !data || !player?.isConnected || !wave) return;
      activeReview = { active, data, player };
      const duration = +active.duration_seconds, list = data.markers || [];
      const time = seconds => {
        const ticks = Math.round(seconds * 100);
        return b.playbackTime(Math.floor(ticks / 100)) + "." + String(ticks % 100).padStart(2, "0");
      };
      const label = m => t("review." + m.kind) + " · " + time(m.start) + " – " + time(m.end);
      wave.querySelector(".wave-marks")?.remove();
      checks.hidden = false;
      if (!list.length) {
        checks.innerHTML = '<span class="review-clear">✓ ' + esc(t("review.clear")) + '</span>';
        return;
      }
      const marks = document.createElement("div"); marks.className = "wave-marks";
      marks.innerHTML = list.map((m,i) => `<button type="button" data-mark="${i}" data-kind="${esc(m.kind)}"
        style="left:${100*m.start/duration}%;width:${100*(m.end-m.start)/duration}%"
        aria-label="${esc(label(m))}" title="${esc(label(m))}"></button>`).join("");
      wave.append(marks);
      checks.innerHTML = `<details><summary>${esc(t("review.title"))} · ${esc(t("review.count", { count: data.count }))}</summary>
        <p class="desk-hint">${esc(t("review.hint"))}</p>
        <div class="check-list">${list.map((m,i) => `<button class="text-button" type="button" data-mark="${i}">${esc(label(m))}</button>`).join("")}</div></details>`;
      const jump = event => {
        const marker = list[Number(event.target.closest("[data-mark]")?.dataset.mark)];
        if (!marker) return;
        const seek = $("result-seek");
        seek.value = Math.max(0, marker.start - .2);
        seek.dispatchEvent(new Event("input")); seek.focus({ preventScroll: true });
      };
      marks.onclick = checks.onclick = jump;
    }

    const streamer = sectionPlayer(b);
    const manager = modelManager(b);
    const queue = createQueue(b, selectTab, openResult);
    function sync() {
      syncLibrary(); manager.paint(); queue.sync(); layout();
      const seconds = state.plan.state === "ready" ? estimate(state.plan.value, state.history) : null;
      $("render-estimate").hidden = !seconds;
      if (seconds) setText("render-estimate", t("desk.estimate", { time: seconds }));
      $("listen-during").disabled = !$("split-long-text").checked || !!b.selectedVoice()?.character_effect;
      if (!state.modal && state.stopped) streamer.stop();
      if (activeReview && !activeReview.player.isConnected) activeReview = null;
    }
    function refreshLocale() {
      streamer.paint(); recent(); sync();
      if (activeReview) review(activeReview.active, activeReview.data, activeReview.player);
    }
    return { sync, refreshLocale, showLibrary, syncLibrary, remember, tags, voices, starButton, recent, review,
      filtered: () => filter !== "all", managing: manager.busy, listen: streamer.listen, finishListening: streamer.finishListening };
  }
  window.StudioWorkspace = { init, estimate, tagList, restorable, createQueue, sectionPlayer };
})();
