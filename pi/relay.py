#!/usr/bin/env python3
"""
SmartWC relay — bridges WebSocket clients to the Arduino over USB serial.
Sends a safety stop whenever a client disconnects.
"""

import asyncio
import logging
import serial
import websockets

logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s %(levelname)s %(message)s',
    datefmt='%H:%M:%S',
)
log = logging.getLogger(__name__)

BAUD  = 9600
PORTS = ('/dev/ttyACM0', '/dev/ttyUSB0', '/dev/ttyACM1', '/dev/ttyUSB1')
VALID = frozenset(b'FBLRS')

ser = None


def find_serial():
    for port in PORTS:
        try:
            s = serial.Serial(port, BAUD, timeout=0.1)
            log.info("Arduino connected on %s", port)
            return s
        except serial.SerialException:
            pass
    log.warning("No Arduino found — commands will be dropped until one connects")
    return None


def serial_write(byte: bytes):
    global ser
    if ser is None or not ser.is_open:
        ser = find_serial()
    if ser:
        try:
            ser.write(byte)
        except serial.SerialException:
            log.warning("Serial write failed, will retry on next command")
            ser = None


async def handler(websocket, path=None):
    log.info("Client connected: %s", websocket.remote_address)
    try:
        async for msg in websocket:
            cmd = msg.strip().upper()
            if len(cmd) == 1 and ord(cmd) in VALID:
                serial_write(cmd.encode())
                log.info("→ Arduino: %s", cmd)
    except websockets.exceptions.ConnectionClosed:
        pass
    finally:
        serial_write(b'S')  # safety stop on any disconnect
        log.info("Client disconnected: %s", websocket.remote_address)


async def main():
    global ser
    ser = find_serial()
    async with websockets.serve(handler, '127.0.0.1', 8765):
        log.info("Relay listening on ws://127.0.0.1:8765")
        await asyncio.Future()


asyncio.run(main())
