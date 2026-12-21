/// A segment the SDK made: its own SegmentBuilder, version 0.1.0. Replay
/// `r-0123456789abcdef0123456789abcdef`, 3 seconds:
///
/// - frames at 0 ms (red) and 1000 ms (blue), 4x8 PNGs, of a 360x780 screen;
/// - three taps near (100, 200) at 1200, 1500 and 1800 ms, a rage tap;
/// - a swipe at (300, 400) from 2500 to 2700 ms;
/// - screen `/home`, one error, identity `user-1`.
///
/// Kept as text, because tests in the browser cannot read files.
library;

import 'dart:convert';
import 'dart:typed_data';

final Uint8List sdkSegment = base64Decode(
  'QURaMQAAAW8fiwgAAAAAAAATjZLNboMwEITfZc5OhPnPvkHP7a3KwQEjohCg2ISiiHevbAIV'
  '+aHlYnvFtzM79hUXEGdoZF2I/i0Fodk43PX8IIzinTgkqczuz2BQ8gvkmFWpY1VaUG04GER5'
  'O4r/9DmmstRH3YPQKtnYDqOXdy0a/aFAPApDz7l9DOpFXZbpourZagfyGXJQzFB0IC90tg5D'
  'kYOi2G6TKpUJCJ081Gaw9AS6ohRnCUJWtFrLBszEBGfLtw4GhqwRZ6lAn1doG0OVZXYtZAmK'
  'jKJQuckASwsn2YN008qBWZRbk5Y21D1+eInvGXTVJvmvC+6aVt+2p5mrB7njrs6FMsOkVVeC'
  'oa6OpZmJ+GTCDf4g2/opF8yK/o3ju3hN0Z3J4A9yqThz8U1x/Nka9dYEvRkM1sGl3oS504Te'
  'nIy/nqk/keEjGSzIc3WRT8nogQzWbsM3b0ElTVUU01MYxdMetDGaw374AUxecpbnAwAAiVBO'
  'Rw0KGgoAAAANSUhEUgAAAAQAAAAICAIAAABRUclSAAAAEUlEQVR4nGO4o6EBRwy04wAAtVEl'
  'geVs8pkAAAAASUVORK5CYIKJUE5HDQoaCgAAAA1JSERSAAAABAAAAAgIAgAAAFFRyVIAAAAR'
  'SURBVHicY9AIuANHDLTjAACMYCqBSPr4KAAAAABJRU5ErkJggg==',
);
