# SmartWC

A self-contained wireless robot controller.  
The Raspberry Pi broadcasts its own WiFi network. You connect your phone, open a browser, and drive the robot with your voice or on-screen buttons — no internet required.

---

## How It Works

```
Your Phone
  │  Chrome → Web Speech API (Android on-device STT)
  │  WebSocket commands: F / B / L / R / S
  ▼
Raspberry Pi 3  (WiFi AP  192.168.4.1)
  ├── hostapd       → broadcasts SSID "smartwc"
  ├── dnsmasq       → DHCP + DNS spoof (smartwc.test → 192.168.4.1)
  ├── nginx         → serves the frontend
  └── smartwc-relay → WebSocket → USB Serial
         │
         │ USB cable
         ▼
  Arduino UNO → L298N → Motors
```

Everything on the Pi starts automatically on every boot.  
Run `setup.sh` once, and the device is permanently configured.

---

## Parts List

| Part | Notes |
|------|-------|
| Raspberry Pi 3 B or B+ | Built-in 2.4 GHz WiFi required |
| MicroSD card (≥8 GB, Class 10) | |
| Arduino UNO | Any revision |
| L298N motor driver module | The common blue module with heatsink |
| 2-wheel chassis with DC motors | |
| USB-A to USB-B cable | Pi → Arduino |
| Motor power supply | 7–12 V DC; separate from Pi (e.g. 2× 18650 or 9 V) |
| 5 V 2.5 A power supply for Pi | Official Pi PSU recommended |
| Jumper wires (male–male) | 6 wires needed |

---

## 1 — Wiring

### 1.1  Arduino UNO ↔ L298N

| Arduino Pin | L298N Pin | Function |
|-------------|-----------|----------|
| Pin 5 | IN1 | Left motor — direction A |
| Pin 6 | IN2 | Left motor — direction B |
| Pin 7 | IN3 | Right motor — direction A |
| Pin 8 | IN4 | Right motor — direction B |
| GND | GND | **Common ground (mandatory)** |
| 5V | 5V | Logic power for L298N |

### 1.2  L298N speed-enable jumpers

Leave **both ENA and ENB jumpers installed**.  
This connects the enable pins to 5 V permanently, running both motors at full speed.

### 1.3  L298N ↔ Motors and battery

| L298N Terminal | Connect to |
|----------------|------------|
| OUT1 | Left motor wire A |
| OUT2 | Left motor wire B |
| OUT3 | Right motor wire A |
| OUT4 | Right motor wire B |
| 12V (Vcc) | Motor battery + |
| GND | Motor battery − |

> **Motor battery ground must share the GND rail with the Arduino.**  
> Connect motor battery − to both L298N GND *and* Arduino GND.

### 1.4  Wiring diagram

```
  Arduino UNO                    L298N Module
 ┌─────────────┐               ┌──────────────────────┐
 │      Pin 5  ├───────────────┤ IN1                  │
 │      Pin 6  ├───────────────┤ IN2   ENA ─[jumper]  │
 │      Pin 7  ├───────────────┤ IN3                  │
 │      Pin 8  ├───────────────┤ IN4   ENB ─[jumper]  │
 │         5V  ├───────────────┤ 5V                   │
 │        GND  ├──────────┬────┤ GND                  │
 └─────────────┘          │    │                      │
       │                  │    │ OUT1 ──── Left  (+)  ⚙
       │ USB-B cable       │    │ OUT2 ──── Left  (-)  ⚙
       │                  │    │                      │
 ┌─────┴───────┐          │    │ OUT3 ──── Right (+)  ⚙
 │ Raspberry   │          │    │ OUT4 ──── Right (-)  ⚙
 │   Pi 3      │          │    │                      │
 └─────────────┘          └────┤ 12V ─── Battery (+)  │
                               │ GND ─── Battery (-)  │
                               └──────────────────────┘
```

### 1.5  Calibration notes

If a motor spins the **wrong direction** — swap that motor's two wires on its OUT pair (e.g. swap OUT1 and OUT2).  
If **left and right are swapped** — swap the Motor A pair (OUT1/OUT2) with the Motor B pair (OUT3/OUT4).

---

## 2 — Flash the Arduino

1. Install the [Arduino IDE](https://www.arduino.cc/en/software).
2. Connect the Arduino to your computer with the USB-B cable.
3. Open **`arduino/smartwc.ino`** from this repo.
4. In the IDE: **Tools → Board → Arduino UNO**.
5. In the IDE: **Tools → Port → select your Arduino's port**.
6. Click **Upload** (→).
7. Wait for *"Done uploading"*.

> The Arduino is now ready. Reconnect the USB-B cable to the Raspberry Pi.

---

## 3 — Set Up the Raspberry Pi

### 3.1  Flash Pi OS Lite to the SD card

1. Download and install **[Raspberry Pi Imager](https://www.raspberrypi.com/software/)**.
2. Click **Choose Device** → Raspberry Pi 3.
3. Click **Choose OS** → *Raspberry Pi OS (other)* → **Raspberry Pi OS Lite (32-bit)**.
4. Click **Choose Storage** → select your SD card.
5. Click the **gear icon** (⚙) or "Edit Settings" to open Advanced Options:

| Setting | Value |
|---------|-------|
| Hostname | `smartwc` (optional, makes initial SSH easier) |
| **Enable SSH** | ✅ checked — *Use password authentication* |
| Username | choose one (e.g. `pi`) |
| Password | choose a strong password |
| Configure WiFi | set your home WiFi here *only* for initial setup (optional — ethernet is simpler) |
| Locale / timezone | set to yours |

6. Click **Save**, then **Write**. Wait for it to finish.

### 3.2  First boot

1. Insert the SD card into the Pi.
2. Connect the Pi to your router with an **ethernet cable**.  
   *(This is only needed to download packages during setup. You can remove it after.)*
3. Connect power to the Pi. Wait ~45 seconds.
4. Find the Pi's IP address on your router's admin page, or use:
   ```
   ping -c1 smartwc.local
   ```
5. SSH into the Pi:
   ```bash
   ssh pi@smartwc.local
   # or
   ssh pi@<IP address shown on router>
   ```

### 3.3  Clone this repo and run setup

Inside the SSH session:

```bash
sudo apt-get install -y git
git clone https://github.com/YOUR_USERNAME/smartwc.git
sudo bash smartwc/pi/setup.sh
```

The script will:
- Install all dependencies (`hostapd`, `dnsmasq`, `nginx`, `python3-serial`, etc.)
- Configure the WiFi AP, DHCP, DNS spoofing, web server, and serial relay
- Register every component as a **systemd service** that starts on every boot
- Enable SSH on the AP network
- Reboot automatically after 10 seconds

> **That's it.** Remove the ethernet cable after the Pi reboots.  
> From this point on, just power on the Pi and everything starts by itself.

---

## 4 — Using SmartWC

### 4.1  Connect your phone

1. On your Android phone, go to **WiFi settings**.
2. Connect to the network: **`smartwc`** (no password).
3. Android will show *"Connected, no internet"* — this is expected. **Keep the connection.**  
   If Android asks "Stay connected?" — tap **Yes**.

### 4.2  Open the controller

In **Chrome** on your Android phone, navigate to:

```
http://smartwc.test
```

> If Chrome doesn't resolve `smartwc.test`, try **`http://192.168.4.1`** directly.

### 4.3  Voice control

1. Tap the **🎤 microphone button** to start listening.
2. Speak a command:

| Say | Action |
|-----|--------|
| "forward" / "go" / "ahead" | Drive forward |
| "back" / "reverse" | Drive backward |
| "left" | Pivot left |
| "right" | Pivot right |
| "stop" / "halt" | Stop |

3. Tap the mic button again to stop listening. The robot stops automatically.

### 4.4  Button control

The arrow buttons below the mic provide **hold-to-move** control:  
press and hold to move, release to stop. Useful for precise positioning.

---

## 5 — SSH Access from a Connected Device

Once your phone or laptop is connected to the `smartwc` WiFi, you can SSH into the Pi at any time:

```bash
ssh pi@192.168.4.1
```

Replace `pi` with whatever username you set in Pi Imager.

**From Android** — use an app such as [Termux](https://termux.dev) or [JuiceSSH](https://juicessh.com):
```
Host: 192.168.4.1
Port: 22
Username: pi   (or your chosen username)
```

This is useful for checking logs, updating the frontend, or rebooting the Pi remotely.

---

## 6 — Service Management

All components run as systemd services. Use these commands over SSH if needed:

```bash
# Check status of everything
sudo systemctl status hostapd dnsmasq nginx smartwc-relay

# View live relay logs (shows each command sent to Arduino)
sudo journalctl -u smartwc-relay -f

# Restart a single service
sudo systemctl restart smartwc-relay

# Reboot the Pi cleanly
sudo reboot
```

To update the frontend after editing `index.html`:
```bash
# On the Pi (from the cloned repo directory):
sudo cp smartwc/pi/index.html /var/www/smartwc/index.html
# No restart needed — nginx serves it immediately.
```

To update the relay after editing `relay.py`:
```bash
sudo cp smartwc/pi/relay.py /opt/smartwc/relay.py
sudo systemctl restart smartwc-relay
```

---

## 7 — Troubleshooting

**"smartwc" WiFi doesn't appear after reboot**
```bash
sudo systemctl status hostapd
sudo journalctl -u hostapd -n 30
```
Common cause: another process grabbed `wlan0`. Try `sudo reboot`.

**`smartwc.test` doesn't resolve / page won't load**
- Make sure you're connected to the `smartwc` WiFi (not your home WiFi).
- Try the direct IP: `http://192.168.4.1`
- Check dnsmasq: `sudo systemctl status dnsmasq`

**Mic button does nothing / shows "network" error**
The Android offline speech pack isn't installed. Fix:
1. On your phone: **Settings → General Management → Language → On-device speech recognition**  
   (exact path varies by Android version; search for *"offline speech"*).
2. Download the **English** language pack.
3. Reload the page and try again.

**Robot doesn't move / relay shows "No Arduino found"**
- Check the USB cable is connected between Pi and Arduino.
- Run `ls /dev/ttyACM* /dev/ttyUSB*` on the Pi to see if Arduino is detected.
- Check relay logs: `sudo journalctl -u smartwc-relay -n 20`

**One motor spins the wrong way**
Swap that motor's two wires on the L298N output terminals (e.g. swap OUT1 and OUT2).

**Left and right are swapped**
Swap the Motor A terminal pair (OUT1/OUT2) with Motor B (OUT3/OUT4) on the L298N.

---

## Pin Reference

```
Arduino UNO
─────────────────────────────────────────────
Pin 5   → L298N IN1   (left  motor, dir A)
Pin 6   → L298N IN2   (left  motor, dir B)
Pin 7   → L298N IN3   (right motor, dir A)
Pin 8   → L298N IN4   (right motor, dir B)
GND     → L298N GND + motor battery −
5V      → L298N 5V
USB-B   → Raspberry Pi USB-A
─────────────────────────────────────────────
L298N ENA jumper: INSTALLED (full speed)
L298N ENB jumper: INSTALLED (full speed)
─────────────────────────────────────────────
Serial baud rate: 9600
Commands:  F=forward  B=back  L=left  R=right  S=stop
```
