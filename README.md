# AppleEmu — Apple //e emulator for macOS (Godot port of AppleWin)

An Apple II emulator for macOS, built by porting the **AppleWin** emulator core to
**Godot 4** as a GDExtension. The emulation core (CPU, memory and soft switches,
Disk II, NTSC video, speaker, Mockingboard) is AppleWin's own C++ source, linked
statically — it is not a re-implementation. Godot only provides the window, menus
and audio output.

![Boulder Dash gameplay](docs/screenshots/boulderdash-gameplay.png)

## Highlights

- **AppleWin 1.32.1.0 emulation core** — 6502 / 65C02 CPU, //e memory and soft
  switches, Disk II with nibble-level access, NTSC composite artifact colour,
  speaker, and the Mockingboard sound card.
- **Selectable machine model** — Apple II (original), Apple II Plus,
  Apple //e (original), Apple //e (enhanced).
- **Per-slot card configuration** — Disk II, hard disk controller, Super Serial
  Card, parallel printer, mouse interface, Mockingboard / Phasor / SAM,
  Saturn 128K, Z-80 SoftCard, Uthernet I/II, VidHD, 4Play, SNES MAX.
  Changing cards restarts the machine with the new configuration.
- **Disk drive mechanical sounds** — the stepper motor clicks, seek ratchet,
  spindle whir, track-0 grind and insert/eject thunks are played back from real
  5.25" drive recordings, triggered by the emulated stepper pulses.
  (See [Drive sounds](#drive-sounds).)
- **Game controller support** — D-pad and left analog stick drive the Apple II
  paddles (`$C064`–`$C067`); every pad button can be assigned to a joystick
  button or a keyboard key. "Cursor control" lets the arrow keys act as the
  joystick.
- **AppleWin-style UI** — menu bar, 560×384 screen at 2× scale, drive LEDs,
  track display, caps-lock LED, speed control, tabbed settings dialog.

![Boulder Dash title screen](docs/screenshots/boulderdash-title.png)

## Requirements

- macOS on **Intel (x86_64)** — the shipped GDExtension and export template are
  x86_64 only. It runs on Apple Silicon through Rosetta 2.
- **Godot 4.5.x** (developed against 4.5.2).
- For building: Xcode Command Line Tools (`clang++`), CMake 3.13+.

## Build

```sh
# 1) AppleWin core + GDExtension (debug dylib)
sh native/build.sh

# 2) optional: release dylib
TARGET=release sh native/build.sh

# 3) run from source
./run.sh
```

`run.sh` looks for Godot in `~/Applications/Godot.app`, `/Applications/Godot.app`
or `tools/Godot.app`; override with `GODOT=/path/to/Godot`.

### Rebuilding the extension (optional)

**The prebuilt GDExtension libraries are committed**, so a fresh clone runs with
`./run.sh` without any native build. Only rebuild when you change
`native/src/awgdext.cpp` or the AppleWin sources — that needs godot-cpp, whose
static libraries (83 MB) are excluded from the repository. Build them once:

```sh
git clone --depth 1 --branch godot-4.5-stable \
    https://github.com/godotengine/godot-cpp.git /tmp/godot-cpp

# macOS patch: godot-cpp drops the TLS wrapper symbols that macOS/Clang needs.
# In include/godot_cpp/classes/wrapped.hpp replace
#   #if defined(MACOS_ENABLED) && defined(HOT_RELOAD_ENABLED)
# with
#   #if defined(__APPLE__)

cd /tmp/godot-cpp
scons platform=macos target=template_debug   arch=x86_64 -j8
scons platform=macos target=template_release arch=x86_64 -j8
cp bin/libgodot-cpp.macos.*.x86_64.a \
   <repo>/native/thirdparty/godot-cpp/bin/
```

The matching headers are already in `native/thirdparty/godot-cpp/{include,gen,gdextension}`.

### Export a macOS app bundle

```sh
mkdir -p build/macOS
"$HOME/Applications/Godot.app/Contents/MacOS/Godot" --path . \
  --export-release "macOS" "$PWD/build/macOS/AppleWin.app"
open build/macOS/AppleWin.app
```

Godot's stock 4.5.2 macOS export template only ships `*.universal` binaries, so
the template was repacked with `lipo -thin x86_64` renamed to
`godot_macos_release.x86_64` / `godot_macos_debug.x86_64` inside
`~/Library/Application Support/Godot/export_templates/4.5.2.stable/macos.zip`.

## Usage

Insert a disk with **Disk → Insert Disk 1…** (⇧F1) or **Insert Disk 2…** (⇧F2),
or drag a disk image onto the window. The emulator starts idle at the BASIC
prompt; inserting a disk into drive 1 boots it.

| Shortcut | Action |
|---|---|
| ⇧F10 | Toggle full screen |
| ⇧F1 / ⇧F2 | Insert disk into drive 1 / 2 |
| F12 | Reset |
| ⇧F12 | Cold boot (power cycle) |
| ⇧Insert | Paste clipboard text |

Menus: **File** (Settings, Quit), **Disk** (insert / eject / swap / recent disks),
**View** (video mode, scan lines, full screen), **Sound** (drive sounds),
**Controller** (enable, detect, button mapping), **Machine** (reset, pause,
speed), **Help**.

Supported disk images: `.dsk .do .po .nib .woz .2mg .2img .zip .gz`.

Settings are stored in `config.json` **next to the executable** (the project
folder when running from source), falling back to Godot's `user://` directory if
that location is read-only. A log is written to `user://applewin.log`
(**Help → Open Log Folder**).

## Drive sounds

The mechanical noise of a 5.25" floppy drive is part of the Apple II experience,
so the emulator plays it back in sync with the emulated drive:

- Triggered by the **emulated stepper motor pulses** — one click per head step,
  a ratcheting burst for multi-track seeks, and a heavy grind when the head
  bottoms out on the track-0 stop.
- The spindle whir starts when the drive motor spins up (read / write / spin
  states) and fades out when it stops.
- Insert and eject thunks come from the disk-name change, so mounting an image
  sounds like a physical drive.

The samples are real recordings of an IBM PC 5.25" drive (Panasonic JU-475-5)
by **Andres del Campo** ([RetroDriveSounds](https://github.com/andresdelcampo/RetroDriveSounds)),
trimmed, resampled to 44.1 kHz and level-normalised. They are licensed
**CC BY 4.0** — see `assets/drive_sounds/CREDITS.txt`. The single-step tick is
synthesised and tuned to that drive's spectrum (164 / 491 / 818 Hz).

Drive sounds can be toggled in **Sound → Drive Sounds** or the Advanced tab of
the settings dialog.

## Project layout

```
main.gd                     UI, menus, input, settings persistence
settings_dialog.gd          tabbed settings (Configuration / Input / Slots / Advanced)
disk_sound.gd               drive sound playback
native/src/awgdext.cpp      GDExtension: AppleWinNode, GodotFrame, GodotPaddle, sound buffer
native/applewin/            AppleWin core (GPLv2) + cross-platform layer
native/build.sh             builds the core and the GDExtension
addons/applewin_core/       .gdextension manifest + built libraries
assets/drive_sounds/        drive recordings (CC BY 4.0) + CREDITS
rom/APPLE2E.ROM             Apple //e enhanced ROM
docs/screenshots/           screenshots used by this README
```

## ROMs

**Yes — ROM images are bundled with this port.** AppleWin stores its firmware
images in its `resource/` folder; they are compiled into the `apple2roms` static
library and linked into the GDExtension, so a built `AppleWin.app` contains the
ROMs and needs no external files. The project tree also ships
`rom/APPLE2E.ROM` (Apple //e enhanced), which is packed into the `.pck` and used
for the enhanced //e model. All other models use the embedded images.

Nothing has to be downloaded, but see the copyright note below.

## Copyright and license

This project is distributed under the **GNU General Public License v2** (see
`LICENSE`) because it is a derivative work of AppleWin.

- **AppleWin** — <https://github.com/AppleWin/AppleWin> — GPLv2.
  The emulation core in `native/applewin/` comes from AppleWin 1.32.1.0
  (cross-platform tree by audetto), with the GPLv2 license retained in
  `native/applewin/LICENSE`.
- **godot-cpp** — <https://github.com/godotengine/godot-cpp> — MIT.
- **Godot Engine** — <https://godotengine.org> — MIT.
- **Drive sound recordings** — Andres del Campo / RetroDriveSounds,
  **CC BY 4.0**. See `assets/drive_sounds/CREDITS.txt` and
  `assets/drive_sounds/LICENSE-CC-BY-4.0.txt`. This license is separate from the
  GPLv2 that covers the code.
- **Apple II firmware (ROMs)** — © Apple Inc. The ROM images are Apple's
  copyrighted firmware. They are included only because the upstream AppleWin
  project distributes them for emulation/preservation purposes; they are **not**
  covered by this project's GPLv2 license. Remove them if you do not have the
  right to use them.
- **Disk images (e.g. Boulder Dash)** — **not** included. `Boulder Dash` is
  © First Star Software and is still commercially sold; the screenshots above
  were taken with a legally obtained copy. Supply your own images in `dsk/`.

Apple II, Apple //e and Disk II are trademarks of Apple Inc. This project is not
affiliated with or endorsed by Apple Inc.

---

# AppleEmu — macOS용 Apple //e 에뮬레이터 (AppleWin Godot 포팅)

**AppleWin** 에뮬레이터 코어를 **Godot 4** GDExtension으로 포팅한 macOS용 Apple II
에뮬레이터입니다. CPU·메모리·소프트 스위치·Disk II·NTSC 비디오·스피커·Mockingboard
등 에뮬레이션 코어는 **AppleWin의 C++ 소스를 그대로 정적 링크**해서 사용하며,
직접 재구현하지 않았습니다. Godot은 창·메뉴·오디오 출력만 담당합니다.

## 주요 기능

- **AppleWin 1.32.1.0 에뮬레이션 코어** — 6502 / 65C02 CPU, //e 메모리와 소프트
  스위치, 니블 단위 Disk II, NTSC 컴포지트 아티팩트 컬러, 스피커, Mockingboard 사운드 카드
- **머신 모델 선택** — Apple II(오리지널), Apple II Plus, Apple //e(오리지널),
  Apple //e(enhanced)
- **슬롯별 카드 구성** — Disk II, 하드디스크 컨트롤러, SSC, 패러렐 프린터, 마우스
  인터페이스, Mockingboard·Phasor·SAM, Saturn 128K, Z-80 SoftCard, Uthernet I/II,
  VidHD, 4Play, SNES MAX. 카드를 바꾸면 새 구성으로 콜드 부팅됩니다.
- **디스크 구동 사운드** — 스테퍼 모터 클릭, 시크 래칫, 스핀들 회전음, 트랙 0
  그라인드, 삽입/이젝트 소리를 실제 5.25" 드라이브 녹음으로 재생합니다.
- **게임패드 지원** — D-패드와 왼쪽 아날로그 스틱이 Apple II 패들(`$C064`~`$C067`)을
  구동하며, 버튼별로 조이스틱 버튼이나 키보드 키를 지정할 수 있습니다.
- **AppleWin 스타일 UI** — 메뉴바, 560×384 화면 2배 표시, 드라이브 LED, 트랙 표시,
  Caps Lock LED, 속도 조절, 탭형 설정 창

## 준비 사항

- macOS **Intel(x86_64)** — 배포되는 GDExtension과 export 템플릿이 x86_64 전용입니다.
  Apple Silicon에서는 Rosetta 2로 동작합니다.
- **Godot 4.5.x** (4.5.2 기준)
- 빌드 시: Xcode Command Line Tools(`clang++`), CMake 3.13 이상

## 빌드 방법

```sh
sh native/build.sh              # 코어 + GDExtension(디버그)
TARGET=release sh native/build.sh   # 릴리즈 dylib (선택)
./run.sh                        # 소스에서 실행
```

### 익스텐션 재빌드 (선택)

**미리 빌드된 GDExtension 라이브러리가 저장소에 포함되어 있어**, 새로 클론해도
`./run.sh`로 바로 실행됩니다. 네이티브 빌드는 `native/src/awgdext.cpp`나 AppleWin
소스를 수정했을 때만 필요하며, 이때 godot-cpp 정적 라이브러리(약 83MB, 저장소에서
제외됨)를 아래처럼 한 번 빌드해 주세요.

```sh
git clone --depth 1 --branch godot-4.5-stable \
    https://github.com/godotengine/godot-cpp.git /tmp/godot-cpp

# macOS 패치: godot-cpp의 TLS 래퍼 심볼이 macOS/Clang에서 누락됩니다.
# include/godot_cpp/classes/wrapped.hpp 에서
#   #if defined(MACOS_ENABLED) && defined(HOT_RELOAD_ENABLED)
# 를
#   #if defined(__APPLE__)
# 로 바꿉니다.

cd /tmp/godot-cpp
scons platform=macos target=template_debug   arch=x86_64 -j8
scons platform=macos target=template_release arch=x86_64 -j8
cp bin/libgodot-cpp.macos.*.x86_64.a \
   <저장소>/native/thirdparty/godot-cpp/bin/
```

필요한 헤더는 `native/thirdparty/godot-cpp/{include,gen,gdextension}`에 이미 포함되어
있습니다.

### macOS 앱(.app)으로 내보내기

```sh
mkdir -p build/macOS
"$HOME/Applications/Godot.app/Contents/MacOS/Godot" --path . \
  --export-release "macOS" "$PWD/build/macOS/AppleWin.app"
open build/macOS/AppleWin.app
```

Godot 4.5.2 기본 export 템플릿은 `*.universal` 바이너리만 제공하므로,
`~/Library/Application Support/Godot/export_templates/4.5.2.stable/macos.zip` 안의
바이너리를 `lipo -thin x86_64`로 정리해 `godot_macos_release.x86_64` /
`godot_macos_debug.x86_64` 이름으로 다시 패키징해서 사용했습니다.

## 사용법

**Disk → Insert Disk 1…**(⇧F1) 또는 **Insert Disk 2…**(⇧F2)로 디스크를 넣거나,
디스크 이미지를 창에 드래그 앤 드롭하면 됩니다. 시작 시에는 BASIC 프롬프트에서
대기하며, 1번 드라이브에 디스크를 넣으면 부팅합니다.

| 단축키 | 동작 |
|---|---|
| ⇧F10 | 전체화면 전환 |
| ⇧F1 / ⇧F2 | 1번 / 2번 드라이브에 디스크 삽입 |
| F12 | 리셋 |
| ⇧F12 | 콜드 부팅(전원 재투입) |
| ⇧Insert | 클립보드 텍스트 붙여넣기 |

지원 이미지 형식: `.dsk .do .po .nib .woz .2mg .2img .zip .gz`

설정은 실행 파일 옆 **`config.json`** 에 저장됩니다(소스 실행 시에는 프로젝트 폴더,
쓰기 불가 위치면 Godot의 `user://`). 로그는 `user://applewin.log`
(**Help → Open Log Folder**).

## 디스크 구동 사운드

5.25" 드라이브의 기계음은 Apple II 경험의 일부이므로, 에뮬레이터는 드라이브 동작에
맞춰 소리를 재생합니다.

- **에뮬레이트된 스테퍼 모터 펄스**로 트리거 — 헤드 이동 1회당 클릭 1회, 여러 트랙
  이동 시 래칫 소리, 트랙 0 스톱에 닿으면 묵직한 그라인드
- 모터가 돌기 시작하면(read / write / spin) 스핀들 회전음이 페이드인되고, 멈추면 사라짐
- 디스크 이름이 바뀌면 삽입/이젝트 소리 재생

사운드는 IBM PC 5.25" 드라이브(Panasonic JU-475-5)의 **실제 녹음**이며, 녹음자는
**Andres del Campo**([RetroDriveSounds](https://github.com/andresdelcampo/RetroDriveSounds))입니다.
트리밍·44.1kHz 리샘플·레벨 정규화를 거쳤고 라이선스는 **CC BY 4.0**입니다
(`assets/drive_sounds/CREDITS.txt` 참고). 단일 스텝 틱만 합성음으로, 해당 드라이브의
스펙트럼(164 / 491 / 818Hz)에 맞춰 만들었습니다.

**Sound → Drive Sounds** 또는 설정 창 Advanced 탭에서 끌 수 있습니다.

## ROM 안내

**예 — 이 포팅에는 ROM 이미지가 함께 포함되어 배포됩니다.** AppleWin은 펌웨어
이미지를 `resource/` 폴더에 두는데, 이것이 `apple2roms` 정적 라이브러리로 컴파일되어
GDExtension에 링크되므로, 빌드된 `AppleWin.app`에는 ROM이 내장되어 별도 파일이
필요 없습니다. 프로젝트에는 `rom/APPLE2E.ROM`(Apple //e enhanced)도 포함되어
`.pck`에 들어가며 enhanced //e 모델에 사용됩니다. 나머지 모델은 내장 이미지를 씁니다.

따로 내려받을 필요는 없지만, 아래 저작권 주의 사항을 확인해 주세요.

## 저작권 및 라이선스

이 프로젝트는 **GNU General Public License v2**로 배포됩니다(`LICENSE`).
AppleWin의 2차적 저작물이기 때문입니다.

- **AppleWin** — <https://github.com/AppleWin/AppleWin> — GPLv2.
  `native/applewin/`의 에뮬레이션 코어는 AppleWin 1.32.1.0(audetto의 크로스플랫폼
  트리)에서 가져왔으며, GPLv2 라이선스 전문이 `native/applewin/LICENSE`에 있습니다.
- **godot-cpp** — <https://github.com/godotengine/godot-cpp> — MIT
- **Godot Engine** — <https://godotengine.org> — MIT
- **드라이브 사운드 녹음** — Andres del Campo / RetroDriveSounds, **CC BY 4.0**.
  `assets/drive_sounds/CREDITS.txt`와 `assets/drive_sounds/LICENSE-CC-BY-4.0.txt`를
  참고하세요. 이 라이선스는 코드의 GPLv2와 별개입니다.
- **Apple II 펌웨어(ROM)** — © Apple Inc. ROM 이미지는 Apple의 저작물입니다.
  업스트림 AppleWin이 에뮬레이션·보존 목적으로 배포하고 있어 함께 포함했으며,
  **이 프로젝트의 GPLv2 적용 대상이 아닙니다.** 사용 권리가 없다면 삭제하세요.
- **디스크 이미지(예: Boulder Dash)** — **포함하지 않았습니다.** `Boulder Dash`는
  © First Star Software이며 현재도 판매 중입니다. 위 스크린샷은 정당하게 취득한
  사본으로 촬영했습니다. 디스크 이미지는 직접 준비해 `dsk/`에 넣어 주세요.

Apple II, Apple //e, Disk II는 Apple Inc.의 상표입니다. 이 프로젝트는 Apple Inc.와
제휴하거나 승인받지 않았습니다.
