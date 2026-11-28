#!/usr/bin/env python3
"""Archivo de pantalla para la BeoVision 4-50 (panel Panasonic TH-50PHD7 sin su
BeoSystem) conectada al iMac por un convertidor HDMI→VGA.

La pantalla da por el cable un EDID con su modo propio mal escrito (1366×806 y
una sincronía imposible) y el convertidor le añade un bloque HDMI de TV: macOS
solo ofrece 1080p, 720p y 480p, y la pantalla no conoce 1080p (la corre). Este
archivo sustituye el EDID para macOS por uno correcto con los modos que la
pantalla sí conoce. Se instala en /Library/Displays/... (necesita contraseña)
y se quita borrando el archivo."""
import plistlib, struct, sys

def dtd(clock_mhz, ha, hfp, hsw, hbp, va, vfp, vsw, vbp, flags, size=(1100, 620)):
    hb, vb = hfp + hsw + hbp, vfp + vsw + vbp
    c = round(clock_mhz * 100)
    return bytes([c & 0xFF, c >> 8, ha & 0xFF, hb & 0xFF, (ha >> 8) << 4 | hb >> 8,
                  va & 0xFF, vb & 0xFF, (va >> 8) << 4 | vb >> 8, hfp & 0xFF, hsw & 0xFF,
                  (vfp & 0xF) << 4 | (vsw & 0xF),
                  (hfp >> 8) << 6 | (hsw >> 8) << 4 | (vfp >> 4) << 2 | (vsw >> 4),
                  size[0] & 0xFF, size[1] & 0xFF, (size[0] >> 8) << 4 | size[1] >> 8, 0, 0, flags])

def checksum(block):
    return block + bytes([(-sum(block)) & 0xFF])

# Its own mode, 48.39 kHz / 60.03 Hz as in its EDID: 1792 × 806 in total at
# 86.71 MHz, active start 394 px after the sync (as the EDID says), vertical as
# XGA (806 lines). Negative syncs, as in its EDID. 1360 wide too, for graphics
# cards that want widths in multiples of 8 (same start, 6 px less at the end).
native1366 = dtd(86.71, 1366, 32, 181, 213, 768, 3, 6, 29, 0x18)
native1360 = dtd(86.71, 1360, 38, 181, 213, 768, 3, 6, 29, 0x18)
limits = bytes([0, 0, 0, 0xFD, 0, 48, 120, 15, 110, 17, 0, 0x0A]) + b"\x20" * 6   # 48–120 Hz, 15–110 kHz, ≤170 MHz
name = bytes([0, 0, 0, 0xFC, 0]) + b"BeoVision4-50"
base = bytearray()
base += bytes.fromhex("00ffffffffffff00")
base += bytes.fromhex("34a927a036060000")      # same maker, model and serial (the app keeps its settings)
base += bytes([0x0a, 0x0f, 1, 3])              # week 10 of 2005, EDID 1.3
base += bytes([0x80, 0x6e, 0x3e, 0x78, 0x8a])  # digital, 110 × 62 cm, gamma 2.2, first timing preferred
base += bytes.fromhex("daffa3584aa22917494b")  # its own colours
base += bytes([0x21, 0x4B, 0x00])              # 640×480@60, 800×600@60/75, 1024×768@60/75, 1280×1024@75
base += bytes.fromhex("8180" "8140" "6140" "4540" "818f" "614f" "0101" "0101")  # 1280×1024@60, 1280×960@60, 1024×768@60, 800×600@60, 1280×1024@75, 1024×768@75
base += native1360 + native1366 + limits + name
base += bytes([1])                              # one extension: the spare modes
assert len(base) == 127, len(base)
base = checksum(bytes(base))
# Extension with only two timings (no HDMI/TV data, so macOS treats it as a monitor):
# 1920×1080 and 1280×720, the ones that work today, in case the others do not.
ext = bytearray([2, 3, 4, 0])
ext += dtd(148.5, 1920, 88, 44, 148, 1080, 4, 5, 36, 0x1E)
ext += dtd(74.25, 1280, 110, 40, 220, 720, 5, 5, 20, 0x1E)
ext += bytes(127 - len(ext))
ext = checksum(bytes(ext))
edid = base + ext
plist = {"DisplayProductName": "BeoVision 4-50", "DisplayVendorID": 0x34a9, "DisplayProductID": 0xa027, "IODisplayEDID": edid}
out = sys.argv[1] if len(sys.argv) > 1 else "DisplayProductID-a027"
with open(out, "wb") as f: plistlib.dump(plist, f, fmt=plistlib.FMT_XML)
print("archivo:", out, "·", len(edid), "bytes de EDID")
