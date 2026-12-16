#!/usr/bin/env python3
"""Draws the Flisk Control icon: the Flisk Browser tile and colours, with voice waves around a pointer.

python3 scripts/icon.py > resources/control.svg
"""
from math import cos, sin, tau

COLOURS = ["#f472b6", "#e879f9", "#c084fc", "#818cf8", "#38bdf8", "#2dd4bf", "#4ade80", "#a3e635", "#facc15", "#fb923c", "#f87171", "#fb7185"]
LENGTHS = [8.5, 4.5]  # a voice rises and falls, so long and short bars take turns
BARS, INNER, SWIRL = 24, 17.5, 0.26


def at(radius: float, angle: float) -> str:
    return f"{32 + radius * cos(angle):.2f} {32 + radius * sin(angle):.2f}"


print('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" role="img" aria-label="Flisk Control"><title>Flisk Control</title>')
print('  <defs><linearGradient id="p" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#d1fae5"/><stop offset="1" stop-color="#22c55e"/></linearGradient></defs>')
print('  <rect width="64" height="64" rx="15" fill="#0b0b12"/>')
print('  <g fill="none" stroke-width="2.5" stroke-linecap="round">')
for i in range(BARS):
    a, outer = tau * i / BARS, INNER + LENGTHS[i % 2]
    print(f'    <path d="M{at(INNER, a)}Q{at((INNER + outer) / 2 + 0.6, a + SWIRL * 0.35)} {at(outer, a + SWIRL)}" stroke="{COLOURS[i * len(COLOURS) // BARS]}"/>')
print('  </g>')
print('  <path d="M26.2 21.6v19.2l4.9-4.5 3.3 7.2 3.7-1.7-3.2-7h6.7z" fill="url(#p)" stroke="url(#p)" stroke-width="2" stroke-linejoin="round"/>')
print('</svg>')
