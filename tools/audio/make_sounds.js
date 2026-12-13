#!/usr/bin/env node
// Synthesizes the original vehicle sounds into assets/audio/. Plain Node, no packages.
//   node tools/audio/make_sounds.js
// Mono, 44.1 kHz, 16-bit WAV. Everything is generated from math here (no samples, nothing third-party).
// Nothing is uploaded for you. Upload the files yourself, then paste the asset ids like this
// (an empty id stays silent, with no errors):
//   assets/audio/siren_base.wav   -> Vehicles.SIREN_SOUND   (src/shared/Vehicles.luau). Siren.speedAt sweeps the pitch.
//   assets/audio/horn.wav         -> HORN_SOUND             (src/shared/Siren.luau). Looped while X is held.
//   assets/audio/air_horn.wav     -> AIR_HORN_SOUND         (src/shared/Siren.luau). Emergency vehicles.
//   assets/audio/signal_tick.wav  -> SIGNAL_TICK_SOUND      (src/shared/Siren.luau). One-shot, played for people in the car.
//   assets/audio/engine_loop.wav  -> ENGINE_SOUND           (src/shared/Siren.luau). Idle loop; clients pitch it with speed.
// The four loops are exactly 1.000 s with whole numbers of cycles of every component, so the seam is continuous.
// The script writes the files, reads them back, and prints peak, RMS and the loop seam for each.

const fs = require("fs");
const path = require("path");

const RATE = 44100;
const OUT = path.join(__dirname, "..", "..", "assets", "audio");

// Deterministic random numbers (mulberry32) so a rerun makes identical files
function rng(seed) {
	let a = seed >>> 0;
	return function () {
		a = (a + 0x6d2b79f5) >>> 0;
		let t = a;
		t = Math.imul(t ^ (t >>> 15), t | 1);
		t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
		return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
	};
}

function buffer(seconds) {
	return new Float64Array(Math.round(seconds * RATE));
}

// Scales so the largest sample is `peak` (0..1)
function normalize(buf, peak) {
	let max = 0;
	for (const v of buf) max = Math.max(max, Math.abs(v));
	const k = peak / max;
	for (let i = 0; i < buf.length; i++) buf[i] *= k;
	return buf;
}

// Adds a sine of an integer frequency (whole cycles in a 1 s loop)
function addSine(buf, freq, amp, phase) {
	const w = (2 * Math.PI * freq) / RATE;
	for (let i = 0; i < buf.length; i++) buf[i] += amp * Math.sin(w * i + phase);
}

// siren_base: steady, harmonic-rich tone at 760 Hz (PlaybackSpeed 1). The wail sweeps it between about 600 and 1100 Hz.
function sirenBase() {
	const buf = buffer(1);
	const f0 = 760;
	for (let h = 1; h <= 10; h++) {
		// Bright, slightly hollow: strong low harmonics, odd ones a little ahead
		const amp = (1 / Math.pow(h, 0.85)) * (h % 2 === 1 ? 1 : 0.7);
		addSine(buf, f0 * h, amp, 0);
	}
	return normalize(buf, 0.8);
}

// horn: two tones a major third apart (400 and 500 Hz) with a little buzz, like a dual-tone car horn
function horn() {
	const buf = buffer(1);
	for (const f of [400, 500]) {
		for (let h = 1; h <= 7; h++) addSine(buf, f * h, 1 / Math.pow(h, 1.1), 0.3 * h);
	}
	// 100 Hz buzz from the diaphragm (whole cycles, so it loops)
	for (let i = 0; i < buf.length; i++) buf[i] *= 1 + 0.18 * Math.sin((2 * Math.PI * 100 * i) / RATE);
	return normalize(buf, 0.8);
}

// air_horn: lower, fuller chord of three notes (311, 392, 466 Hz), more harmonics
function airHorn() {
	const buf = buffer(1);
	for (const f of [311, 392, 466]) {
		for (let h = 1; h <= 10; h++) addSine(buf, f * h, 1 / Math.pow(h, 0.75), 0.5 * h + f);
	}
	for (let i = 0; i < buf.length; i++) buf[i] *= 1 + 0.08 * Math.sin((2 * Math.PI * 50 * i) / RATE);
	return normalize(buf, 0.85);
}

// engine_loop: an idle at about 28 firing pulses a second, rough harmonics, a low rumble made of many
// fixed-frequency sines (so it is "noise" that still loops), and a slow wobble. PlaybackSpeed pitches it up.
function engineLoop() {
	const buf = buffer(1);
	const r = rng(7);
	for (let h = 1; h <= 26; h++) {
		const amp = Math.pow(0.86, h - 1) * (h === 1 ? 0.7 : 1);
		addSine(buf, 28 * h, amp, r() * 2 * Math.PI);
	}
	for (let f = 30; f <= 420; f += 3) {
		addSine(buf, f, (0.09 * (0.7 + r() * 0.6)) / Math.sqrt(f / 30), r() * 2 * Math.PI);
	}
	for (let i = 0; i < buf.length; i++) {
		const t = i / RATE;
		buf[i] *= 1 + 0.16 * Math.sin(2 * Math.PI * 7 * t + 1) + 0.07 * Math.sin(2 * Math.PI * 14 * t + 2);
	}
	// Soft saturation so peaks are rounded, not clipped
	for (let i = 0; i < buf.length; i++) buf[i] = Math.tanh(buf[i] * 0.55);
	return normalize(buf, 0.7);
}

// signal_tick: one 0.7 s one-shot. A sharp "tick" at 0 s (on) and a softer, lower "tock" at 0.35 s (off).
function signalTick() {
	const buf = buffer(0.7);
	const r = rng(21);
	function click(at, freq, decay, gain) {
		const start = Math.round(at * RATE);
		for (let i = 0; i < Math.round(0.06 * RATE); i++) {
			const t = i / RATE;
			const env = Math.exp(-t / decay);
			const noise = (r() * 2 - 1) * Math.exp(-t / 0.0012);
			const body = Math.sin(2 * Math.PI * freq * t) * env + 0.45 * Math.sin(2 * Math.PI * freq * 2.4 * t) * Math.exp(-t / (decay * 0.5));
			if (start + i < buf.length) buf[start + i] += gain * (body + 0.6 * noise);
		}
	}
	click(0, 2300, 0.004, 1);
	click(0.35, 1700, 0.0045, 0.7);
	return normalize(buf, 0.8);
}

// WAV (16-bit PCM mono) ---------------------------------------------------------------------
function writeWav(file, samples) {
	const data = Buffer.alloc(samples.length * 2);
	for (let i = 0; i < samples.length; i++) {
		const v = Math.max(-1, Math.min(1, samples[i]));
		data.writeInt16LE(Math.round(v * 32767), i * 2);
	}
	const header = Buffer.alloc(44);
	header.write("RIFF", 0);
	header.writeUInt32LE(36 + data.length, 4);
	header.write("WAVE", 8);
	header.write("fmt ", 12);
	header.writeUInt32LE(16, 16);
	header.writeUInt16LE(1, 20); // PCM
	header.writeUInt16LE(1, 22); // mono
	header.writeUInt32LE(RATE, 24);
	header.writeUInt32LE(RATE * 2, 28);
	header.writeUInt16LE(2, 32);
	header.writeUInt16LE(16, 34);
	header.write("data", 36);
	header.writeUInt32LE(data.length, 40);
	fs.writeFileSync(file, Buffer.concat([header, data]));
}

function readWav(file) {
	const b = fs.readFileSync(file);
	const rate = b.readUInt32LE(24);
	const channels = b.readUInt16LE(22);
	const n = b.readUInt32LE(40) / 2;
	const s = new Int16Array(n);
	for (let i = 0; i < n; i++) s[i] = b.readInt16LE(44 + i * 2);
	return { rate, channels, s };
}

// Numbers from the written file: peak, RMS, and for loops the seam.
// seam = |first - last sample|, the step taken when the loop wraps. seamVsMax divides it by the biggest
// sample-to-sample step anywhere else in the file: 1.00 or less means the wrap is no bigger than a normal step
// of the wave itself, so there is no click. (typicalStep is the RMS step, for scale.)
function measure(name, loop) {
	const { rate, channels, s } = readWav(path.join(OUT, name + ".wav"));
	let peak = 0;
	let sumSq = 0;
	let stepSq = 0;
	let maxStep = 0;
	let clipped = 0;
	for (let i = 0; i < s.length; i++) {
		peak = Math.max(peak, Math.abs(s[i]));
		sumSq += s[i] * s[i];
		if (Math.abs(s[i]) >= 32767) clipped++;
		if (i > 0) {
			stepSq += (s[i] - s[i - 1]) ** 2;
			maxStep = Math.max(maxStep, Math.abs(s[i] - s[i - 1]));
		}
	}
	const rms = Math.sqrt(sumSq / s.length);
	const stepRms = Math.sqrt(stepSq / (s.length - 1));
	const db = (v) => (20 * Math.log10(v / 32768)).toFixed(2);
	const row = { name, rate, channels, seconds: (s.length / rate).toFixed(3), peak: db(peak) + " dBFS", rms: db(rms) + " dBFS", clipped };
	if (loop) {
		const seam = Math.abs(s[0] - s[s.length - 1]);
		row.seamJump = seam;
		row.typicalStep = stepRms.toFixed(1);
		row.maxStep = maxStep;
		row.seamVsMax = (seam / maxStep).toFixed(2);
	} else {
		row.firstLast = `${s[0]} / ${s[s.length - 1]}`;
	}
	return row;
}

const sounds = [
	{ name: "siren_base", make: sirenBase, loop: true },
	{ name: "horn", make: horn, loop: true },
	{ name: "air_horn", make: airHorn, loop: true },
	{ name: "engine_loop", make: engineLoop, loop: true },
	{ name: "signal_tick", make: signalTick, loop: false },
];

fs.mkdirSync(OUT, { recursive: true });
const rows = [];
for (const sound of sounds) {
	writeWav(path.join(OUT, sound.name + ".wav"), sound.make());
	rows.push(measure(sound.name, sound.loop));
}
console.table(rows);
