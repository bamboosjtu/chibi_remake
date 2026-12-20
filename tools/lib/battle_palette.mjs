// CB.EXE 0041DE5A..0041DE72 uses owner - 1, clamped at zero. The blitter
// adds the low byte of the signed offset to indices 0x4B..0x55 only.
export const TEAM_OFFSETS = Object.freeze([0, 0, 199, 90, 53])

export function teamRamps(palette) {
  if (palette.length !== 256) throw new Error('Expected all 256 colors of BATTLE.PAL')
  return Object.fromEntries(TEAM_OFFSETS.map((offset, owner) => [
    owner, { offset, colors: Array.from({length:11}, (_, i) => palette[(0x4b + i + offset) & 255]) }
  ]))
}
