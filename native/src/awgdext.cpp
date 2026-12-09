// Godot GDExtension frontend for the AppleWin emulator core.
#include <godot_cpp/classes/image.hpp>
#include <godot_cpp/classes/image_texture.hpp>
#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/string.hpp>

#include "StdAfx.h"

#include "Interface.h"
#include "Core.h"
#include "CPU.h"
#include "Video.h"
#include "NTSC.h"
#include "Utilities.h"
#include "CardManager.h"
#include "Card.h"
#include "Disk.h"
#include "DiskImage.h"
#include "Keyboard.h"
#include "Memory.h"
#include "Speaker.h"
#include "linux/paddle.h"
#include "Speaker.h"
#include "Joystick.h"
#include "Registry.h"
#include "linux/context.h"
#include "linux/keyboardbuffer.h"
#include "linux/linuxsoundbuffer.h"
#include "frontends/common2/gnuframe.h"
#include "frontends/common2/programoptions.h"
#include "frontends/common2/ptreeregistry.h"
#include "resource/resource.h"

#include <chrono>
#include <cstring>
#include <fstream>
#include <memory>
#include <string>
#include <vector>

using namespace godot;

namespace
{

class GodotSoundBuffer : public LinuxSoundBuffer
{
public:
    GodotSoundBuffer(DWORD dwBufferSize, DWORD nSampleRate, int nChannels, const char *pszVoiceName)
        : LinuxSoundBuffer(dwBufferSize, nSampleRate, nChannels, pszVoiceName)
    {
    }

    size_t readFrames(int16_t *out, size_t maxFrames)
    {
        if (!out || maxFrames == 0 || myChannels == 0)
            return 0;

        const size_t bytesWanted = maxFrames * myChannels * sizeof(int16_t);
        LPVOID p1 = nullptr;
        LPVOID p2 = nullptr;
        DWORD b1 = 0;
        DWORD b2 = 0;
        const DWORD bytes = Read((DWORD)bytesWanted, &p1, &b1, &p2, &b2);
        if (bytes == 0)
            return 0;

        const size_t frames1 = b1 / (myChannels * sizeof(int16_t));
        const size_t frames2 = b2 / (myChannels * sizeof(int16_t));
        if (b1)
            memcpy(out, p1, b1);
        if (b2)
            memcpy(out + frames1 * myChannels, p2, b2);
        return frames1 + frames2;
    }

    size_t channels() const { return myChannels; }

};

// Gamepad-driven Apple II joystick/paddle. AppleWin reads $C061-$C063 (buttons)
// and $C064-$C067 (analog axes) through Paddle::instance.
class GodotPaddle : public Paddle
{
public:
    bool getButton(int i) const override
    {
        return (i >= 0 && i < 2) ? m_buttons[i] : false;
    }

    double getAxis(int i) const override
    {
        if (i < 0 || i > 3)
            return 0.0;
        return m_axes[i];
    }

    void setAxis(int i, double value)
    {
        if (i < 0 || i > 3)
            return;
        m_axes[i] = std::max(-1.0, std::min(1.0, value));
    }

    void setButton(int i, bool pressed)
    {
        if (i >= 0 && i < 2)
            m_buttons[i] = pressed;
    }

    void setCentering(bool value) { m_centering = value; }

private:
    double m_axes[4] = {0.0, 0.0, 0.0, 0.0};
    bool m_buttons[2] = {false, false};
    bool m_centering = true;
};

struct CardChoice
{
    SS_CARDTYPE type;
    const char *name;
};

const CardChoice kSlot1to7Choices[] = {
    {CT_Empty, "Empty"},
    {CT_Disk2, "Disk II"},
    {CT_GenericHDD, "Hard Disk Controller"},
    {CT_GenericPrinter, "Parallel Printer"},
    {CT_MouseInterface, "Mouse Interface"},
    {CT_Saturn128K, "Saturn 128K"},
    {CT_SSC, "Super Serial Card"},
    {CT_FourPlay, "4Play Joystick"},
    {CT_SNESMAX, "SNES MAX"},
    {CT_MockingboardC, "Mockingboard"},
    {CT_Phasor, "Phasor"},
    {CT_SAM, "SAM"},
    {CT_Uthernet, "Uthernet I"},
    {CT_Uthernet2, "Uthernet II"},
    {CT_VidHD, "VidHD"},
    {CT_Z80, "Z-80 SoftCard"},
    {CT_GenericClock, "Generic Clock"},
    {CT_Echo, "Echo"},
};

const CardChoice kSlot0Choices[] = {
    {CT_Empty, "Empty"},
    {CT_LanguageCard, "Language Card"},
    {CT_LanguageCardIIe, "Language Card //e"},
    {CT_Saturn128K, "Saturn 128K"},
};

const char *CardTypeName(SS_CARDTYPE type)
{
    switch (type)
    {
    case CT_Empty: return "Empty";
    case CT_Disk2: return "Disk II";
    case CT_SSC: return "Super Serial Card";
    case CT_MockingboardC: return "Mockingboard C";
    case CT_GenericPrinter: return "Generic Printer";
    case CT_GenericHDD: return "Generic HDD";
    case CT_GenericClock: return "Clock";
    case CT_MouseInterface: return "Mouse Interface";
    case CT_Z80: return "Z80 SoftCard";
    case CT_Phasor: return "Phasor";
    case CT_SAM: return "SAM";
    case CT_Extended80Col: return "Extended 80-Column";
    case CT_RamWorksIII: return "RamWorks III";
    case CT_LanguageCard: return "Language Card";
    case CT_LanguageCardIIe: return "Language Card //e";
    case CT_Saturn128K: return "Saturn 128K";
    case CT_FourPlay: return "4Play";
    case CT_SNESMAX: return "SNES MAX";
    case CT_Uthernet: return "Uthernet";
    case CT_Uthernet2: return "Uthernet II";
    default: return "Other";
    }
}

class GodotFrame : public common2::GNUFrame
{
public:
    explicit GodotFrame(const common2::EmulatorOptions &options) : GNUFrame(options) {}

    void VideoPresentScreen() override {}

    int FrameMessageBox(LPCSTR lpText, LPCSTR, UINT) override
    {
        lastMessage = lpText ? lpText : "";
        return IDOK;
    }

    std::shared_ptr<SoundBuffer> CreateSoundBuffer(
        uint32_t dwBufferSize, uint32_t nSampleRate, int nChannels, const char *pszVoiceName) override
    {
        auto buffer = std::make_shared<GodotSoundBuffer>(dwBufferSize, nSampleRate, nChannels, pszVoiceName);
        // Speaker, Mockingboard and any future card voices are mixed together.
        if (pszVoiceName && std::strcmp(pszVoiceName, "Spkr") == 0)
        {
            sound = buffer;
        }
        else if (pszVoiceName && std::strcmp(pszVoiceName, "MB") == 0)
        {
            mbSound = buffer;
            fprintf(stderr, "[applewin] Mockingboard sound buffer stored (channels=%d rate=%u)\n", nChannels, nSampleRate);
        }
        else
        {
            auxSounds.push_back(buffer);
        }
        return buffer;
    }

    void executeCycles(uint32_t cycles) { Execute(cycles); }

    std::pair<const unsigned char *, unsigned int> GetResourceData(WORD id) const override
    {
        // The user-supplied ROM only replaces the enhanced //e image; every other
        // model falls back to the ROM embedded in the core.
        if (id == IDR_APPLE2E_ENHANCED_ROM && customRom.size() == 16384)
            return {customRom.data(), (unsigned int)customRom.size()};
        return GNUFrame::GetResourceData(id);
    }

    std::vector<unsigned char> customRom;
    std::shared_ptr<GodotSoundBuffer> sound;
    std::shared_ptr<GodotSoundBuffer> mbSound;
    std::vector<std::shared_ptr<GodotSoundBuffer>> auxSounds;
    std::string lastMessage;
};

class AppleWinNode : public Node
{
    GDCLASS(AppleWinNode, Node)

public:
    AppleWinNode() = default;
    ~AppleWinNode() override { shutdown(); }

    bool initialize(const String &romPath, const String &disk1, const String &disk2, bool bootDisk, int machineType)
    {
        if (running)
            return true;

        m_machineType = machineType;

        g_bDisableDirectSound = false;
        g_bDisableDirectSoundMockingboard = false;

        m_logger = std::make_unique<LoggerContext>(false);
        m_registry = std::make_shared<common2::PTreeRegistry>();
        m_registryContext = std::make_unique<RegistryContext>(m_registry);

        if (romPath.length() > 0)
        {
            // Kept for API compatibility; the matching ROM is embedded in the core.
            m_romPath = romPath.utf8().get_data();
        }

        common2::EmulatorOptions options;
        options.fixedSpeed = false;
        options.noAudio = false;
        options.autoBoot = true;

        m_frame = std::make_shared<GodotFrame>(options);
        SetFrame(m_frame);

        if (!m_romPath.empty())
        {
            std::ifstream rom(m_romPath, std::ios::binary);
            if (rom)
            {
                std::vector<unsigned char> data((std::istreambuf_iterator<char>(rom)), std::istreambuf_iterator<char>());
                if (data.size() == 16384)
                    m_frame->customRom = std::move(data);
            }
        }

        // Mockingboard C in slot 4 (AppleWin's default, made explicit here).
        m_registry->putDWord(RegGetConfigSlotSection(SLOT4), REGVALUE_CARD_TYPE, CT_MockingboardC);

        // With no disk at startup, leave slot 6 empty so the //e ROM falls through
        // to BASIC instead of spinning an empty Disk II drive.
        if (disk1.length() == 0 && disk2.length() == 0)
            m_registry->putDWord(RegGetConfigSlotSection(SLOT6), REGVALUE_CARD_TYPE, CT_Empty);

        // User slot configuration wins over the defaults above. LoadConfiguration()
        // reads these values back, so they have to be in the registry before Begin().
        for (const auto &entry : m_slotOverrides)
            m_registry->putDWord(RegGetConfigSlotSection(entry.first), REGVALUE_CARD_TYPE, entry.second);

        m_diskBooted = false;
        m_lastDiskAction = "none";

        m_paddle = std::make_shared<GodotPaddle>();
        Paddle::instance = m_paddle;

        // Machine model decides which ROM image and memory layout the core builds.
        // It must live in the registry: InitialiseEmulator() -> LoadConfiguration()
        // reloads the model from there and would overwrite a plain SetApple2Type().
        m_registry->putDWord(REG_CONFIG, REGVALUE_APPLE2_TYPE, (uint32_t)m_machineType);
        SetApple2Type((eApple2Type)m_machineType);

        m_frame->Begin();
        running = true;

        if (disk1.length() > 0)
            insertDisk(0, disk1, false);
        if (disk2.length() > 0)
            insertDisk(1, disk2, false);

        if (bootDisk && (disk1.length() > 0 || disk2.length() > 0))
        {
            powerCycle();
            m_lastDiskAction = "booted (startup)";
        }

        videoType = (int)GetVideo().GetVideoType();
        present();

        // Let the machine settle so the first visible frame is not the power-on noise.
        for (int i = 0; i < 12; ++i)
            m_frame->ExecuteOneFrame(16667);
        present();
        return true;
    }

    void shutdown()
    {
        if (!running)
            return;
        running = false;
        if (m_frame)
            m_frame->End();
        m_frame.reset();
        m_texture.unref();
        m_image.unref();
        SetFrame(std::shared_ptr<FrameBase>());
        m_registry.reset();
        m_registryContext.reset();
        m_logger.reset();
    }

    void runFrame(double seconds)
    {
        if (!running)
            return;
        if (seconds > 0.1)
            seconds = 0.1;
        if (g_nAppMode == MODE_PAUSED)
            return;
        // The Godot audio backend consumes the speaker ring buffer asynchronously.
        // AppleWin's DirectSound feedback loop only makes sense with its own timer,
        // so keep it out of the CPU pacing here.
        g_nCpuCyclesFeedback = 0;
        const double cycles = g_fCurrentCLK6502 * seconds;
        if (cycles >= 1.0)
            m_frame->executeCycles((uint32_t)cycles);
        present();
    }

    Ref<ImageTexture> getTexture() const { return m_texture; }

    int getVideoWidth() const { return m_width; }
    int getVideoHeight() const { return m_height; }

    PackedVector2Array getAudioFrames(int maxFrames) const
    {
        PackedVector2Array out;
        if (!running || !m_frame || maxFrames <= 0)
            return out;

        std::vector<float> mix((size_t)maxFrames * 2, 0.0f);
        size_t maxRead = 0;

        auto addBuffer = [&](const std::shared_ptr<GodotSoundBuffer> &buf) {
            if (!buf)
                return;
            const size_t channels = buf->channels();
            if (channels == 0)
                return;
            std::vector<int16_t> raw((size_t)maxFrames * channels);
            const size_t frames = buf->readFrames(raw.data(), (size_t)maxFrames);
            if (frames == 0)
                return;
            for (size_t i = 0; i < frames; ++i)
            {
                const float l = (float)raw[i * channels + 0] / 32768.0f;
                const float r = channels >= 2 ? (float)raw[i * channels + 1] / 32768.0f : l;
                mix[i * 2 + 0] += l;
                mix[i * 2 + 1] += r;
            }
            if (frames > maxRead)
                maxRead = frames;
        };

        addBuffer(m_frame->sound);
        addBuffer(m_frame->mbSound);
        for (const auto &buf : m_frame->auxSounds)
            addBuffer(buf);

        if (maxRead == 0)
            return out;

        out.resize((int64_t)maxRead);
        for (size_t i = 0; i < maxRead; ++i)
        {
            const float l = std::max(-1.0f, std::min(1.0f, mix[i * 2 + 0]));
            const float r = std::max(-1.0f, std::min(1.0f, mix[i * 2 + 1]));
            out.set((int64_t)i, Vector2(l, r));
        }
        return out;
    }

    void keyEvent(int32_t keycode, int32_t unicode, bool pressed, bool ctrl, bool shift)
    {
        if (!running || !pressed)
            return;

        // Godot Key values (Godot 4): special keys start at 1 << 22 (4194304).
        enum
        {
            K_ESCAPE = 4194305,
            K_TAB = 4194306,
            K_BACKSPACE = 4194308,
            K_ENTER = 4194309,
            K_KP_ENTER = 4194310,
            K_DELETE = 4194312,
            K_LEFT = 4194319,
            K_UP = 4194320,
            K_RIGHT = 4194321,
            K_DOWN = 4194322,
            K_CAPS_LOCK = 4194329,
        };

        if (keycode == K_CAPS_LOCK)
        {
            m_capsLock = !m_capsLock;
            return;
        }

        BYTE ch = 0;
        if (unicode >= 0x20 && unicode <= 0x7e)
            ch = (BYTE)unicode;

        if (keycode >= 'A' && keycode <= 'Z')
        {
            if (ctrl)
            {
                ch = (BYTE)((keycode - 'A') + 0x01);
            }
            else
            {
                // AppleWin semantics: caps lock or shift yields upper case.
                const bool upper = m_capsLock || shift;
                ch = (BYTE)((keycode - 'A') + (upper ? 0x41 : 0x61));
            }
        }

        switch (keycode)
        {
        case K_ENTER:
        case K_KP_ENTER:
            ch = 0x0d;
            break;
        case K_BACKSPACE:
        case K_DELETE:
            ch = 0x7f;
            break;
        case K_LEFT:
            ch = 0x08;
            break;
        case K_RIGHT:
            ch = 0x15;
            break;
        case K_UP:
            ch = 0x0b;
            break;
        case K_DOWN:
            ch = 0x0a;
            break;
        case K_ESCAPE:
            ch = 0x1b;
            break;
        case K_TAB:
            ch = 0x09;
            break;
        default:
            break;
        }

        if (ch)
            addKeyToBuffer(ch);
    }

    void typeText(const String &text)
    {
        if (!running)
            return;
        const CharString utf8 = text.utf8();
        addTextToBuffer(utf8.get_data());
    }

    bool insertDisk(int drive, const String &path, bool boot)
    {
        if (!running || drive < 0 || drive > 1)
            return false;

        const CharString utf8Path = path.utf8();

        const bool insertedCard = GetCardMgr().QuerySlot(SLOT6) != CT_Disk2;
        if (insertedCard)
            GetCardMgr().Insert(SLOT6, CT_Disk2);

        auto &card = dynamic_cast<Disk2InterfaceCard &>(GetCardMgr().GetRef(SLOT6));
        const ImageError_e error = card.InsertDisk(
            drive, utf8Path.get_data(), IMAGE_USE_FILES_WRITE_PROTECT_STATUS, IMAGE_DONT_CREATE);
        if (error != eIMAGE_ERROR_NONE)
        {
            m_lastDiskAction = "failed";
            return false;
        }

        // A card inserted at runtime has not gone through MemInitialize(); install
        // its slot 6 firmware and I/O handlers before power cycling into it.
        if (insertedCard)
            card.InitializeIO(GetCxRomPeripheral());

        // Drive 1 auto-boots only while the machine has not booted a disk yet.
        // Once a program is running, inserting another disk must only mount it
        // (Ultima V-style multi-disk swaps).
        if (boot && drive == 0)
        {
            if (!m_diskBooted)
            {
                powerCycle();
                m_diskBooted = true;
                m_lastDiskAction = "booted";
            }
            else
            {
                m_lastDiskAction = "mounted (machine already running)";
            }
        }
        else
        {
            m_lastDiskAction = "mounted";
        }
        return true;
    }

    void ejectDisk(int drive)
    {
        if (!running || drive < 0 || drive > 1)
            return;
        if (GetCardMgr().QuerySlot(SLOT6) != CT_Disk2)
            return;
        auto &card = dynamic_cast<Disk2InterfaceCard &>(GetCardMgr().GetRef(SLOT6));
        card.EjectDisk(drive);
    }

    void swapDrives()
    {
        if (!running)
            return;
        if (GetCardMgr().QuerySlot(SLOT6) != CT_Disk2)
            return;
        auto &card = dynamic_cast<Disk2InterfaceCard &>(GetCardMgr().GetRef(SLOT6));
        card.DriveSwap();
    }

    // The original Apple ][ ROM has no autostart, so a disk only boots after the
    // user jumps to the Disk II ROM from the monitor. Type it for them.
    void maybeAutoStartDisk2()
    {
        if (m_machineType != A2TYPE_APPLE2)
            return;
        if (!drive1HasDisk())
            return;
        addTextToBuffer("C600R\n");
    }

    void powerCycle()
    {
        if (!running)
            return;

        // Cold boot: power-cycle the machine, then park both heads on track 0 so
        // the boot ROM reads the outermost track like a freshly powered drive.
        setDriveHeadsTrackZero();
        ResetMachineState();
        afterReset();
        maybeAutoStartDisk2();
        m_lastDiskAction = drive1HasDisk() ? "cold boot" : "cold boot (idle)";
    }

    void ctrlReset()
    {
        if (!running)
            return;
        // AppleWin's CtrlReset keeps the head where it is, so restarting with the
        // head off track 0 reads garbage and the machine looks hung.
        // Parking the head makes Reset restart the disk as users expect.
        setDriveHeadsTrackZero();
        CtrlReset();
        afterReset();
        m_lastDiskAction = drive1HasDisk() ? "reset (disk boot)" : "reset (idle)";
    }

    void setDriveHeadsTrackZero()
    {
        if (GetCardMgr().QuerySlot(SLOT6) != CT_Disk2)
            return;
        auto &card = dynamic_cast<Disk2InterfaceCard &>(GetCardMgr().GetRef(SLOT6));
        card.ResetDriveHead(0);
        card.ResetDriveHead(1);
    }

    // A reset restarts the machine mid-frame: the NTSC scanner state belongs to
    // the old frame, so the picture stays blank/garbled until it is redrawn.
    void afterReset()
    {
        if (g_nAppMode == MODE_PAUSED)
            g_nAppMode = MODE_RUNNING;
        NTSC_VideoReinitialize(0, true);
        m_frame->VideoRedrawScreen();
        present();
    }

    void setPaused(bool paused)
    {
        if (!running)
            return;
        g_nAppMode = paused ? MODE_PAUSED : MODE_RUNNING;
        if (!paused && m_frame)
            m_frame->ResetSpeed();
    }

    bool isPaused() const { return g_nAppMode == MODE_PAUSED; }

    void setPaddleAxis(int axis, double value)
    {
        if (m_paddle)
            m_paddle->setAxis(axis, value);
    }

    // 0 = joystick 1 ($C064/$C065), 1 = joystick 2 ($C066/$C067), 2 = both
    void setJoystickPort(int port)
    {
        m_joystickPort = (port < 0 || port > 2) ? 0 : port;
    }

    int getJoystickPort() const { return m_joystickPort; }

    void setJoystickAxes(double x, double y)
    {
        if (!m_paddle)
            return;
        if (m_joystickPort == 0 || m_joystickPort == 2)
        {
            m_paddle->setAxis(0, x);
            m_paddle->setAxis(1, y);
        }
        if (m_joystickPort == 1 || m_joystickPort == 2)
        {
            m_paddle->setAxis(2, x);
            m_paddle->setAxis(3, y);
        }
        if (m_joystickPort == 0)
        {
            m_paddle->setAxis(2, 0.0);
            m_paddle->setAxis(3, 0.0);
        }
        else if (m_joystickPort == 1)
        {
            m_paddle->setAxis(0, 0.0);
            m_paddle->setAxis(1, 0.0);
        }
    }

    void setPaddleButton(int button, bool pressed)
    {
        if (m_paddle)
            m_paddle->setButton(button, pressed);
    }

    void setPaddleCentering(bool enabled)
    {
        if (m_paddle)
            m_paddle->setCentering(enabled);
    }

    bool getPaddleButton(int button) const
    {
        return m_paddle ? m_paddle->getButton(button) : false;
    }

    double getPaddleAxis(int axis) const
    {
        return m_paddle ? m_paddle->getAxis(axis) : 0.0;
    }

    int getPaddleValue(int axis) const
    {
        return m_paddle ? m_paddle->getAxisValue(axis) : 0;
    }

    void setMasterVolume(int volume)
    {
        if (!running)
            return;
        if (volume < 0)
            volume = 0;
        if (volume > 100)
            volume = 100;
        SpkrSetVolume((uint32_t)volume, 100);
        m_masterVolume = volume;
    }

    int getMasterVolume() const { return m_masterVolume; }

    void setRefreshRate(int rate)
    {
        if (!running)
            return;
        GetVideo().SetVideoRefreshRate((VideoRefreshRate_e)rate);
        SetCurrentCLK6502();
    }

    void setSpeed(int speed)
    {
        if (!running)
            return;
        if (speed < 0)
            speed = 0;
        if (speed > 40)
            speed = 40;
        g_dwSpeed = (uint32_t)speed;
        UseClockMultiplier(speed / 10.0);
        SetCurrentCLK6502();
    }

    void setVideoType(int type)
    {
        if (!running)
            return;
        if (type < 0 || type >= NUM_VIDEO_MODES)
            return;
        GetVideo().SetVideoType((VideoType_e)type);
        m_frame->ApplyVideoModeChange();
        videoType = type;
        present();
    }

    int getVideoType() const { return videoType; }

    int getMachineType() const { return m_machineType; }

    void setVideoStyle(int style)
    {
        if (!running)
            return;
        GetVideo().SetVideoStyle((VideoStyle_e)style);
        m_frame->ApplyVideoModeChange();
        present();
    }

    String getDiskName(int drive)
    {
        if (!running || drive < 0 || drive > 1)
            return String();
        if (GetCardMgr().QuerySlot(SLOT6) != CT_Disk2)
            return String();
        auto &card = dynamic_cast<Disk2InterfaceCard &>(GetCardMgr().GetRef(SLOT6));
        if (card.IsDriveEmpty(drive))
            return String();
        return String(card.GetFullName(drive).c_str());
    }

    String getDiskPath(int drive)
    {
        if (!running || drive < 0 || drive > 1)
            return String();
        if (GetCardMgr().QuerySlot(SLOT6) != CT_Disk2)
            return String();
        auto &card = dynamic_cast<Disk2InterfaceCard &>(GetCardMgr().GetRef(SLOT6));
        if (card.IsDriveEmpty(drive))
            return String();
        return String(card.GetFullDiskFilename(drive).c_str());
    }

    void setSlotCard(int slot, int type)
    {
        if (slot < SLOT0 || slot > SLOT7)
            return;
        if (type < 0 || type >= CT_NUM_CARDS)
            return;
        m_slotOverrides[slot] = (SS_CARDTYPE)type;
    }

    int getSlotCard(int slot) const
    {
        if (!running || slot < SLOT0 || slot > SLOT7)
            return CT_Empty;
        return (int)GetCardMgr().QuerySlot(slot);
    }

    Array getSlotChoices(int slot) const
    {
        Array out;
        const CardChoice *list = (slot == SLOT0) ? kSlot0Choices : kSlot1to7Choices;
        const size_t count = (slot == SLOT0) ? (sizeof(kSlot0Choices) / sizeof(kSlot0Choices[0]))
                                             : (sizeof(kSlot1to7Choices) / sizeof(kSlot1to7Choices[0]));
        for (size_t i = 0; i < count; ++i)
        {
            Array pair;
            pair.append(String(list[i].name));
            pair.append((int)list[i].type);
            out.append(pair);
        }
        return out;
    }

    String getSlotConfig() const
    {
        if (!running)
            return String("Emulator not running");
        std::string text;
        for (UINT slot = SLOT0; slot < NUM_SLOTS; ++slot)
        {
            text += "Slot " + std::to_string(slot) + ": " + CardTypeName(GetCardMgr().QuerySlot(slot)) + "\n";
        }
        text += "Aux:  " + std::string(CardTypeName(GetCardMgr().QueryAux()));
        return String(text.c_str());
    }

    bool hasDiskCard() const { return GetCardMgr().QuerySlot(SLOT6) == CT_Disk2; }

    bool drive1HasDisk()
    {
        if (GetCardMgr().QuerySlot(SLOT6) != CT_Disk2)
            return false;
        auto &card = dynamic_cast<Disk2InterfaceCard &>(GetCardMgr().GetRef(SLOT6));
        return !card.IsDriveEmpty(0);
    }

    String getLastDiskAction() const { return String(m_lastDiskAction.c_str()); }

    bool isDriveEmpty(int drive)
    {
        if (!running || drive < 0 || drive > 1)
            return true;
        if (GetCardMgr().QuerySlot(SLOT6) != CT_Disk2)
            return true;
        auto &card = dynamic_cast<Disk2InterfaceCard &>(GetCardMgr().GetRef(SLOT6));
        return card.IsDriveEmpty(drive);
    }

    int getDiskStatus(int drive)
    {
        if (!running || drive < 0 || drive > 1)
            return 0;
        if (GetCardMgr().QuerySlot(SLOT6) != CT_Disk2)
            return 0;
        auto &card = dynamic_cast<Disk2InterfaceCard &>(GetCardMgr().GetRef(SLOT6));
        Disk_Status_e status1 = DISK_STATUS_OFF;
        Disk_Status_e status2 = DISK_STATUS_OFF;
        card.GetLightStatus(&status1, &status2);
        return (int)(drive == 0 ? status1 : status2);
    }

    int64_t getStepperPulses(int drive)
    {
        if (!running || drive < 0 || drive > 1)
            return 0;
        if (GetCardMgr().QuerySlot(SLOT6) != CT_Disk2)
            return 0;
        auto &card = dynamic_cast<Disk2InterfaceCard &>(GetCardMgr().GetRef(SLOT6));
        return (int64_t)card.GetStepperPulseCount(drive);
    }

    double getPhase(int drive)
    {
        if (!running || drive < 0 || drive > 1)
            return 0.0;
        if (GetCardMgr().QuerySlot(SLOT6) != CT_Disk2)
            return 0.0;
        auto &card = dynamic_cast<Disk2InterfaceCard &>(GetCardMgr().GetRef(SLOT6));
        return (double)card.GetPhase(drive);
    }

    int getTrack(int drive)
    {
        if (!running || drive < 0 || drive > 1)
            return 0;
        if (GetCardMgr().QuerySlot(SLOT6) != CT_Disk2)
            return 0;
        auto &card = dynamic_cast<Disk2InterfaceCard &>(GetCardMgr().GetRef(SLOT6));
        return card.GetTrack(drive);
    }

    bool getCapsLock() const { return m_capsLock; }

    String getLastMessage() const { return m_frame ? String(m_frame->lastMessage.c_str()) : String(); }

    bool isRunning() const { return running; }

protected:
    static void _bind_methods()
    {
        ClassDB::bind_method(D_METHOD("initialize", "rom_path", "disk1", "disk2", "boot", "machine"), &AppleWinNode::initialize);
        ClassDB::bind_method(D_METHOD("get_machine_type"), &AppleWinNode::getMachineType);
        ClassDB::bind_method(D_METHOD("shutdown"), &AppleWinNode::shutdown);
        ClassDB::bind_method(D_METHOD("run_frame", "seconds"), &AppleWinNode::runFrame);
        ClassDB::bind_method(D_METHOD("get_texture"), &AppleWinNode::getTexture);
        ClassDB::bind_method(D_METHOD("get_video_width"), &AppleWinNode::getVideoWidth);
        ClassDB::bind_method(D_METHOD("get_video_height"), &AppleWinNode::getVideoHeight);
        ClassDB::bind_method(D_METHOD("get_audio_frames", "max_frames"), &AppleWinNode::getAudioFrames);
        ClassDB::bind_method(D_METHOD("key_event", "keycode", "unicode", "pressed", "ctrl", "shift"), &AppleWinNode::keyEvent);
        ClassDB::bind_method(D_METHOD("type_text", "text"), &AppleWinNode::typeText);
        ClassDB::bind_method(D_METHOD("insert_disk", "drive", "path", "boot"), &AppleWinNode::insertDisk);
        ClassDB::bind_method(D_METHOD("eject_disk", "drive"), &AppleWinNode::ejectDisk);
        ClassDB::bind_method(D_METHOD("swap_drives"), &AppleWinNode::swapDrives);
        ClassDB::bind_method(D_METHOD("power_cycle"), &AppleWinNode::powerCycle);
        ClassDB::bind_method(D_METHOD("ctrl_reset"), &AppleWinNode::ctrlReset);
        ClassDB::bind_method(D_METHOD("set_paused", "paused"), &AppleWinNode::setPaused);
        ClassDB::bind_method(D_METHOD("is_paused"), &AppleWinNode::isPaused);
        ClassDB::bind_method(D_METHOD("set_paddle_axis", "axis", "value"), &AppleWinNode::setPaddleAxis);
        ClassDB::bind_method(D_METHOD("set_joystick_axes", "x", "y"), &AppleWinNode::setJoystickAxes);
        ClassDB::bind_method(D_METHOD("set_joystick_port", "port"), &AppleWinNode::setJoystickPort);
        ClassDB::bind_method(D_METHOD("get_joystick_port"), &AppleWinNode::getJoystickPort);
        ClassDB::bind_method(D_METHOD("set_paddle_button", "button", "pressed"), &AppleWinNode::setPaddleButton);
        ClassDB::bind_method(D_METHOD("set_paddle_centering", "enabled"), &AppleWinNode::setPaddleCentering);
        ClassDB::bind_method(D_METHOD("get_paddle_axis", "axis"), &AppleWinNode::getPaddleAxis);
        ClassDB::bind_method(D_METHOD("get_paddle_value", "axis"), &AppleWinNode::getPaddleValue);
        ClassDB::bind_method(D_METHOD("get_paddle_button", "button"), &AppleWinNode::getPaddleButton);
        ClassDB::bind_method(D_METHOD("set_master_volume", "volume"), &AppleWinNode::setMasterVolume);
        ClassDB::bind_method(D_METHOD("get_master_volume"), &AppleWinNode::getMasterVolume);
        ClassDB::bind_method(D_METHOD("set_refresh_rate", "rate"), &AppleWinNode::setRefreshRate);
        ClassDB::bind_method(D_METHOD("set_speed", "speed"), &AppleWinNode::setSpeed);
        ClassDB::bind_method(D_METHOD("set_video_type", "type"), &AppleWinNode::setVideoType);
        ClassDB::bind_method(D_METHOD("get_video_type"), &AppleWinNode::getVideoType);
        ClassDB::bind_method(D_METHOD("set_video_style", "style"), &AppleWinNode::setVideoStyle);
        ClassDB::bind_method(D_METHOD("get_disk_name", "drive"), &AppleWinNode::getDiskName);
        ClassDB::bind_method(D_METHOD("get_disk_path", "drive"), &AppleWinNode::getDiskPath);
        ClassDB::bind_method(D_METHOD("is_drive_empty", "drive"), &AppleWinNode::isDriveEmpty);
        ClassDB::bind_method(D_METHOD("has_disk_card"), &AppleWinNode::hasDiskCard);
        ClassDB::bind_method(D_METHOD("get_slot_config"), &AppleWinNode::getSlotConfig);
        ClassDB::bind_method(D_METHOD("set_slot_card", "slot", "type"), &AppleWinNode::setSlotCard);
        ClassDB::bind_method(D_METHOD("get_slot_choices", "slot"), &AppleWinNode::getSlotChoices);
        ClassDB::bind_method(D_METHOD("get_slot_card", "slot"), &AppleWinNode::getSlotCard);
        ClassDB::bind_method(D_METHOD("get_last_disk_action"), &AppleWinNode::getLastDiskAction);
        ClassDB::bind_method(D_METHOD("get_disk_status", "drive"), &AppleWinNode::getDiskStatus);
        ClassDB::bind_method(D_METHOD("get_track", "drive"), &AppleWinNode::getTrack);
        ClassDB::bind_method(D_METHOD("get_phase", "drive"), &AppleWinNode::getPhase);
        ClassDB::bind_method(D_METHOD("get_stepper_pulses", "drive"), &AppleWinNode::getStepperPulses);
        ClassDB::bind_method(D_METHOD("get_caps_lock"), &AppleWinNode::getCapsLock);
        ClassDB::bind_method(D_METHOD("get_last_message"), &AppleWinNode::getLastMessage);
        ClassDB::bind_method(D_METHOD("is_running"), &AppleWinNode::isRunning);
    }

private:
    bool running = false;
    std::shared_ptr<GodotPaddle> m_paddle;
    int m_masterVolume = 100;
    int m_joystickPort = 0;
    int m_machineType = 17;
    std::map<int, int> m_slotOverrides;
    bool m_diskBooted = false;
    std::string m_lastDiskAction;
    int videoType = 0;
    bool m_capsLock = true;
    int m_width = 0;
    int m_height = 0;
    std::string m_romPath;

    std::unique_ptr<LoggerContext> m_logger;
    std::shared_ptr<common2::PTreeRegistry> m_registry;
    std::unique_ptr<RegistryContext> m_registryContext;
    std::shared_ptr<GodotFrame> m_frame;

    Ref<Image> m_image;
    Ref<ImageTexture> m_texture;
    std::vector<uint8_t> m_pixels;
    std::chrono::steady_clock::time_point m_lastPresent{};

    void present()
    {
        if (!running || !m_frame)
            return;

        const auto now = std::chrono::steady_clock::now();
        if (m_texture.is_valid() && now - m_lastPresent < std::chrono::milliseconds(12))
            return;
        m_lastPresent = now;

        Video &video = GetVideo();
        const uint8_t *fb = video.GetFrameBuffer();
        if (!fb)
            return;

        const int w = (int)video.GetFrameBufferWidth();
        const int h = (int)video.GetFrameBufferHeight();
        const int bw = (int)video.GetFrameBufferBorderWidth();
        const int bh = (int)video.GetFrameBufferBorderHeight();
        const int cw = (int)video.GetFrameBufferBorderlessWidth();
        const int ch = (int)video.GetFrameBufferBorderlessHeight();
        if (w <= 0 || h <= 0 || cw <= 0 || ch <= 0 || cw > w || ch > h)
            return;

        m_width = cw;
        m_height = ch;
        m_pixels.resize((size_t)cw * ch * 4);

        // AppleWin's framebuffer is BGRA and bottom-up; Godot wants RGBA top-down.
        for (int row = 0; row < ch; ++row)
        {
            const uint8_t *src = fb + (size_t)(h - 1 - row - bh) * w * 4 + bw * 4;
            uint8_t *dst = m_pixels.data() + (size_t)row * cw * 4;
            for (int x = 0; x < cw; ++x)
            {
                dst[x * 4 + 0] = src[x * 4 + 2];
                dst[x * 4 + 1] = src[x * 4 + 1];
                dst[x * 4 + 2] = src[x * 4 + 0];
                dst[x * 4 + 3] = 255;
            }
        }

        PackedByteArray bytes;
        bytes.resize((int64_t)m_pixels.size());
        memcpy(bytes.ptrw(), m_pixels.data(), m_pixels.size());

        if (!m_image.is_valid())
        {
            m_image.instantiate();
            m_image->set_data(cw, ch, false, Image::FORMAT_RGBA8, bytes);
            m_texture = ImageTexture::create_from_image(m_image);
        }
        else
        {
            m_image->set_data(cw, ch, false, Image::FORMAT_RGBA8, bytes);
            m_texture->update(m_image);
        }
    }
};

void initialize_applewin_module(ModuleInitializationLevel p_level)
{
    if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE)
        return;
    GDREGISTER_CLASS(AppleWinNode);
}

void uninitialize_applewin_module(ModuleInitializationLevel p_level)
{
    (void)p_level;
}

} // namespace

extern "C"
{
    GDExtensionBool GDE_EXPORT applewin_library_init(
        GDExtensionInterfaceGetProcAddress p_get_proc_address,
        const GDExtensionClassLibraryPtr p_library,
        GDExtensionInitialization *r_initialization)
    {
        godot::GDExtensionBinding::InitObject init_obj(p_get_proc_address, p_library, r_initialization);
        init_obj.register_initializer(initialize_applewin_module);
        init_obj.register_terminator(uninitialize_applewin_module);
        init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
        return init_obj.init();
    }
}


