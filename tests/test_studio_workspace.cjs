"use strict";
const assert = require("node:assert/strict");
const vm = require("node:vm");
const fs = require("node:fs");
const path = require("node:path");
const { File } = require("node:buffer");
const load = (file, context) => vm.runInNewContext(fs.readFileSync(path.join(__dirname,"../web",file),"utf8"), context, {filename:file});
const key = "wavegen.queue.test";
const id = n => n.toString(16).padStart(32,"0");
const version = "1".repeat(64);
const voice = { id:id(10), name:"Test", revision:version };
const snapshot = (text, seed = 3) => ({ name:voice.name, revision:version, duration:4.5, sections:2,
  draft: { voice_id:voice.id, model_id:"flash", text, seed, speed:1, enhance_output:false } });
function node() {
  return { value:"", textContent:"", disabled:false, hidden:false, dataset:{}, src:"", options:[],
    setAttribute(){},getAttribute(){return "true";},classList:{toggle(){}},querySelector(){return this;},
    addEventListener(){}, removeAttribute(){},pause(){},load(){},play:async()=>{},add(){},replaceChildren(){} };
}
function harness() {
  const elements = new Map(), store = new Map(), timers = [], called = [], notices = [];
  const $ = name => { if (!elements.has(name)) elements.set(name,node()); return elements.get(name); };
  const state = { status:{ data_key:"test",state:"ready" }, plan:{state:"ready"}, connected:true, history:[], voices:[{...voice}] };
  const context = {
    window:{addEventListener(){}}, document:{getElementById:$,querySelector:()=>null,documentElement:{lang:"en"},addEventListener(){}},
    sessionStorage:{getItem:k=>store.get(k),setItem:(k,v)=>store.set(k,v)},
    setTimeout:f=>timers.push(f),clearTimeout(){},performance:{getEntriesByType:()=>[{type:"reload"}]}
  };
  load("workspace.js",context);
  let counter=100;
  const b = { $,state,escapeHtml:String, setText:(name,t)=>$(name).textContent=t, t:x=>x,formatDuration:String,modelName:String,
    selectedVoice:()=>voice,isBusy:()=>state.generating,modelIssue:()=>"", enhancementIssue:()=>"",
    snapshotJob:()=>snapshot("one"),newRequestId:()=>id(counter++), showToast:x=>notices.push(x),
    generate:async j=>{called.push(j);return {status:"done",result:id(2)};} };
  return { $, state, b, context, store, timers, called, notices, api:context.window.StudioWorkspace,
    make:()=>context.window.StudioWorkspace.createQueue(b,()=>{},()=>{}),
    saved:()=>JSON.parse(store.get(key)), tick:async()=>{const job=timers.shift();assert(job);await job();} };
}
async function jobs() {
  const h = harness(), {b, $, state, api, saved, tick, store, called, timers} = h;
  const item = { model_id:"flash",segments:[{frames:250},{frames:750}],synthesis_seconds:1 };
  assert.equal(api.estimate(item,[item]),null);
  assert.equal(api.estimate(item,[item,item,{...item,synthesis_seconds:400},{...item,model_id:"vspec"}]),"1.0");
  assert.deepEqual(Array.from(api.tagList(" calm，calm, English、Soft, a,b,c,d")),["calm","English","Soft","a","b","c"]);
  const queue=h.make();
  queue.sync();
  let release;
  b.generate=job=>{called.push(structuredClone(job));return new Promise(resolve=>{release=resolve;});};
  $("queue-add").onclick();
  const active=tick();
  assert.equal(saved().jobs[0].status,"running");
  assert.equal(saved().jobs[0].requestId,called[0].requestId);
  b.snapshotJob=()=>snapshot("测试",49);
  $("queue-add").onclick();queue.sync();
  assert.equal(called.length,1);
  assert.equal(timers.length,0);
  assert.equal(called[0].draft.text,"one");
  $("queue-pause").onclick();
  release({status:"done",result:id(30)});await active;
  assert.equal(timers.length,0);
  assert.equal(saved().jobs[1].status,"pending");
  const visible = $("queue-list").innerHTML;
  assert(visible.indexOf('data-state="pending"') < visible.indexOf('data-state="done"'));
  assert(!visible.includes('data-action="retry"'), "Pending jobs must not offer retry");
  const restored=h.make();restored.sync();
  assert.equal(timers.length,0);
  $("queue-pause").onclick();
  b.generate=async job=>{called.push(structuredClone(job));return {status:"cancelled"};};
  await tick();assert.equal(called[1].draft.seed,49);assert.equal(called[1].draft.text,"测试");
  assert.equal(saved().jobs[1].status,"cancelled");
  const retry = {dataset:{action:"retry"},closest:()=>({dataset:{id:saved().jobs[1].id}})};
  $("queue-list").onclick({target:{closest:()=>retry}});
  await tick();
  assert.notEqual(called[1].requestId,called[2].requestId);
  $("queue-clear").onclick();assert.equal(saved().jobs.length,0);
  $("queue-add").onclick();state.voices[0].revision="2".repeat(64);
  await tick();assert.equal(saved().jobs[0].note,"queue.changed");assert.equal(called.length,3);
  const posted={...snapshot("prior"),id:id(1),requestId:id(77),status:"running"};
  store.set(key,JSON.stringify({jobs:[posted]}));
  state.history=[{id:id(101),request_id:posted.requestId}];
  h.make().sync();assert.equal(saved().jobs[0].result,id(101));assert.equal(timers.length,0);
  store.set(key,JSON.stringify({jobs:[posted]}));
  state.history=[];h.make().sync();assert.equal(saved().jobs[0].status,"interrupted");assert(saved().paused);
  assert.equal(called.length,3,"A reload must not duplicate active requests");
  console.log("Queue snapshots, sequential execution, pause / resume, retry, revisions, reload, tags and ETA passed.");
}

async function microphone() {
  let Processor;
  const messages=[];
  const worklet = { sampleRate:24000, AudioWorkletProcessor:class { constructor(){this.port={postMessage:d=>messages.push(d)};} },
    registerProcessor:(name,ctor)=>{assert.equal(name,"studio-recorder");Processor=ctor;} };
  load("microphone-worklet.js",worklet);
  const test = new Processor();
  const frame = [new Float32Array(128).fill(.5), new Float32Array(128).fill(-.25)];
  for(let i=0;i<6000;i++) if (!test.process([frame])) break;
  assert(messages.at(-1).done);
  assert.equal(messages.reduce((n,m)=>n+m.frames.length,0),717600);
  assert(messages[0].frames.every(sample=>sample===.125));
  const h=harness(), {context,b,$,state}=h;
  let nodePort, trackStops=0, closed=0, permission=0, file, options;
  const stream={getTracks:()=>[{stop(){trackStops++;}}],getAudioTracks:()=>[{}]};
  Object.assign(context,{
    File,Blob,URL,Option:class{},AbortController,
    navigator:{mediaDevices:{
      enumerateDevices:async()=>[],getUserMedia:async settings=>{permission++;options=settings;return stream;}
    }},
    AudioContext:class {
      constructor(opts){this.sampleRate=opts.sampleRate;this.audioWorklet={addModule:async()=>{}};}
      async resume(){} async close(){closed++;}
      createMediaStreamSource(){return {connect(){},disconnect(){}};}
    },
    AudioWorkletNode:class {constructor(){nodePort=this.port={postMessage(){}};}connect(){}disconnect(){}}
  });
  load("capture.js",context);
  const mic=context.window.StudioCapture;
  assert.equal(mic.level([1,0]).key,"mic.clip");
  assert.equal(mic.level([.002,.002]).key,"mic.quiet");
  assert.equal(mic.level([.2,-.2]).key,"mic.live");
  state.modal={};let capture;
  Object.assign(b,{pauseOtherAudio(){},encodePcmWav:frames=>new Blob([frames]),chooseAudio:f=>file=f,
    updateSaveButton:()=>capture.render()});
  capture=mic.init(b);capture.open();$("mic-tab").onclick();
  assert.equal(permission,0);
  await $("mic-start").onclick(); assert.equal(permission,1);
  assert.equal(options.video,false);
  for(const key of ["noiseSuppression","autoGainControl","echoCancellation"])assert.equal(options.audio[key],false);
  nodePort.onmessage({data:{frames:new Float32Array(24000).fill(.07),done:false}});
  $("mic-stop").onclick();
  nodePort.onmessage({data:{frames:new Float32Array(5),done:true}});
  assert.equal(trackStops,1);assert.equal(closed,1);assert.equal(file,undefined);
  assert.equal($("mic-review").hidden,false);
  $("mic-use").onclick();
  assert.equal(file.name,"microphone.wav");assert.equal(capture.busy(),false);
  let answer;
  context.navigator.mediaDevices.getUserMedia=()=>new Promise(resolve=>{answer=resolve;});
  $("mic-tab").onclick();
  const waiting=$("mic-start").onclick();
  await new Promise(resolve=>setImmediate(resolve));
  capture.close();answer(stream);await waiting;
  assert.equal(trackStops,2,"Late permission response must release the microphone");
  assert.equal(closed,2);
  assert.equal(capture.busy(),false);
  console.log("Synthetic mono mix, 29.9 s recording cap, note levels, review, opt-in and late permission cleanup passed.");
}

(async()=>{await jobs();await microphone();})().catch(err=>{console.error(err);process.exitCode=1;});
