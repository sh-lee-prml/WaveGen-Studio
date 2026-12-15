"use strict";

// Capture uncompressed mono frames without routing the microphone to speakers.
// Send 50 ms blocks, keeping the recorder bounded even in a background tab.
class StudioRecorder extends AudioWorkletProcessor {
  constructor() {
    super();
    this.block = new Float32Array(Math.ceil(sampleRate / 20));
    this.used = this.total = 0;
    this.limit = Math.floor(sampleRate * 29.9);
    this.port.onmessage = () => this.flush(true);
  }
  flush(done) {
    if (this.done) return;
    const frames = this.block.slice(0, this.used);
    this.port.postMessage({ frames, done }, [frames.buffer]);
    this.used = 0;
    this.done = done;
  }
  process(inputs) {
    if (this.done) return false;
    const channels = inputs[0];
    if (!channels?.length) return true;
    for (let i = 0; i < channels[0].length; i++) {
      let sample = 0;
      for (const channel of channels) sample += channel[i];
      this.block[this.used++] = sample / channels.length;
      if (++this.total >= this.limit) { this.flush(true); return false; }
      if (this.used === this.block.length) this.flush(false);
    }
    return true;
  }
}
registerProcessor("studio-recorder", StudioRecorder);
