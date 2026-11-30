# Full flow audit and first GitHub publication

## Automated verification

The initial1.13.3 suite passed233tests with0failures in66.457seconds. A confirmed native headphone test then exposed an acquisition defect that the synthetic writer tests could not detect: with Camera/Microphone On and Mac Audio Off, the user's spoken retry5B2D had exact digital-zero decoded AAC and a stationary ring.

The corrected microphone architecture gives AVFoundation exclusive microphone ownership, preserving original capture timestamps and fixed48kHz mono Float32 PCM. ScreenCaptureKit continues owning the display and Mac Audio, with its microphone route disabled/unregistered. The existing writer/gain/meter/mixer path receives the direct microphone callbacks on its serial queue. Microphone Off invalidates queued generations and releases capture; failed live enables roll back; runtime failures of a committed source stop and preserve the recording. Actor-isolated failure delivery and source-readiness checks prevent late failure/start callbacks from ending a later successful enable.

The first direct-source run passed243tests with0failures. After adding actual first-PCM readiness and explicit session-to-host clock conversion, the final complete run passed **246tests,0failures**,253.512seconds. This includes9hardware-free microphone lifecycle cases,3clock-offset fixtures and a decoded-AAC regression proving pre-mute loud PCM cannot leak after Off→On. Final synthetic Retina overlay60.10fps, screen-only60.45fps, maximum PTS gaps0.0217/0.0183seconds in this workload. Log `/tmp/horus-1.13.4-tests-final.log`.

| Flow | Evidence |
|---|---|
| All8 initial Camera/Microphone/Mac Audio combinations | Decoded H.264/AAC matrix, camera pixels, independent source spectra and silence |
| Live audio Off/On, queued callbacks and delayed PCM | Mixer/export gates, stale-generation AAC regression, canonical direct-microphone output |
| Camera live Off/On, stale enables and retained final frame | Camera policy/model/export tests and stop-time backpressure cases |
| White ring and ordinary voice levels | Native vector/UI geometry, effect envelope, encoded quiet/voice/mute/reenable; system audio isolation |
| Record/countdown/cancel/prepared capture | Full phase holds, concurrent warmup, actual first-frame gates, no pre-commit encoding, cancellation cleanup |
| Stop/save/restart and export fallback | Distinct movies, readable H.264/AAC, final frame/audio tail, preserved original on failed mix/rename |
| Display picker and topology invalidation | Named monitor fixtures, physical-ID selection locking, reordered/disconnected/mode-changed targets |
| Circle placement/resize and Studio | Native canvas/border gestures, min150/max360/default220, expanded ring bounds, fixed/movable window and stable save-footer geometry |

## Native installed checks

Before the microphone correction, native1.13.3 checks observed:

- Record shows Getready1 and3; Cancel during phase1 returns Ready without a saved footer/movie. Studio source switches retain their settings.
- The Recording menu starts a screen-only recording with all3sources Off; native controls reopen during capture, Stop returns Ready with Saved to Downloads, and the fixed layout stays stable.
- D5E7 is a fully decodable23.238s2940×1912 H.264 screen-only MP4, with no audio stream or camera overlay.
- Repeated Record/Stop created distinct saved files. In3ADE, actual camera Off→On appears in saved pixels, circular face diameter changes220→150points with its center preserved, and Mic Off→On restores quiet white ticks. The user forgot to speak in that attempt, so it was not speech acceptance.
- Quit during countdown exits cleanly without a new movie. Quit while actively recording finalizes1DB4, a5.315s H.264 screen-only MP4, and exits. Reopening returns Ready with all3default sources On.
- The confirmed spoken5B2D retry is the red physical-microphone reproduction; it must not be counted as a successful microphone test.

Private inspection manifests and media remain outside the repository under `/tmp/horus-full-flow-*`. No playback, audible tones, speech recognition, network media uploads or browser automation were used.

## Publication preparation

User explicitly selected a new **private** `Darijan-Ducic/Horus` repository and `main`. Created the empty repository and configured origin. GitHub API confirms canonical account ID222661584; the local CLI's old cached login name resolves to that same account.

Read-only publication review found48authentic commits,124HEAD files,340historical blobs (~4.73MB), no build products/recordings/credential-file/provider-token indicators, no deployment workflows and no push hooks. Historical project screenshots and absolute documentation paths remain project history; no new test recordings or private crops are staged. Nothing has been force-pushed or deployed.

## Final installed and spoken acceptance

- Installed the exact stable-signed1.13.4(34) bundle; same signer, file manifest and strict signature checks passed. Swift release build87.58seconds; receipt `/tmp/horus-1.13.4-installed-final.json`.
- BD64 real Camera/Microphone On, Mac Audio Off:46.20seconds H.264/AAC, decoded RMS−38.91dBFS and peak−11.61dBFS. Audio begins14.646milliseconds after video and ends34.896milliseconds before it. Another native start5F1A begins audio18.979milliseconds after video.
- The same encoded white spoke measures approximately3pixels at rest→32/39/30pixels at three audio-energy peaks→3pixels at the end. The camera remains in first and exact final frames. The user confirmed that the live white border moves while speaking. No diagnostic capture client or playback is involved.
- Final native state is Ready, with Camera/Microphone/Mac Audio On. Source Off/On boundaries have decoded-writer and dedicated-service lifecycle coverage; the native3ADE switch check also verified quiet-tick restoration before the source replacement. New hardware interruption or physical unplug tests were not forced.
- The interactive BD64 clip averages about28.17fps on the working laptop; the60fps target is adaptive and not a guaranteed native rate. Coarse audio/ring correspondence and start/end alignment do not establish exact lip synchronization or speech intelligibility.
- UI automation encountered stale window IDs/menu tracking during native checks. A read-only process sample showed a normal status-menu event loop rather than a blocked capture call; no application deadlock was established from those tool timeouts.

Detailed source correction and logs: [direct microphone verification](2026-11-29-direct-microphone-capture.md). Private media proof remains under `/tmp/horus-final-voice-proof`.

## GitHub result

Committed the verified application correction as `0f7f6be` and pushed the complete authentic development history to private [Darijan-Ducic/Horus](https://github.com/Darijan-Ducic/Horus), branch **main**. The initial remote branch was empty, and no deployment workflow or push hook was present. This audit is a separate documentation checkpoint on the same branch. No force push, deployment, private recording or camera-crop upload occurred.

Physical multi-monitor unplug/mode-change and actual OS permission denial were not forced during this session; those paths have automated coverage. Playback intelligibility has not been claimed from numerical PCM measurements.
