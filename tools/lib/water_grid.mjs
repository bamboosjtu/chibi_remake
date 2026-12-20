/**
 * water_grid — 从 MED 地形层导出"可通航水面"（重制版水军寻路用）。
 *
 * 磁贴 u16 布局（tools/lib/terrain_bake.mjs 头注释，CB.EXE FUN_0041db40）：
 *   `[15:12] class | [11:8] ground set | [7:4] sheet col | [3:0] sheet row`
 * 光盘 CB.EXE 45BD14 → 442CB7 → 45A250 按行动者类别检查整个占地。
 * 45A473 先检查地表类别 F、8、9。45A486..45A4DF 再区分水陆。
 * 类 7、13 必须在 3 组 C 列，类 3、8、9、10、11、12 不能进入该列。
 * 最低四位只选择画面变体。3 组其他列和 4 组按陆地规则处理。
 */

export function isDeepWater(tile) {
  return (tile & 0x0ff0) === 0x03c0;
}

export function openGround(tile) {
  const kind = tile >>> 12;
  return tile !== 0xffff && (kind === 0xf || kind === 8 || kind === 9);
}

export function isLandTile(tile) {
  return openGround(tile) && !isDeepWater(tile);
}

/** @param {ReturnType<import('./medmap.mjs').parseMed>} mm */
export function waterCells(mm) {
  const out = new Uint8Array(mm.rows * mm.cols);
  for (let a = 0; a < mm.rows; a++) {
    for (let b = 0; b < mm.cols; b++) {
      const t0 = mm.layers[0][a][b];
      if (!openGround(t0) || !isDeepWater(t0)) continue;
      let clear = true;
      for (let L = 1; L < 3; L++) {
        if (mm.layers[L][a][b] !== 0xffff) { clear = false; break; }
      }
      if (clear) out[a * mm.cols + b] = 1;
    }
  }
  return out;
}

/** 统计：水面格数 / 与陆地相邻（有岸线）的格数。 */
export function waterStats(mm, cells) {
  let water = 0;
  let shore = 0;
  const isLand = (a, b) => {
    if (a < 0 || b < 0 || a >= mm.rows || b >= mm.cols) return false;
    const t0 = mm.layers[0][a][b];
    if (!isLandTile(t0)) return false;
    for (let L = 1; L < 3; L++) {
      if (mm.layers[L][a][b] !== 0xffff) return false;
    }
    return true;
  };
  for (let a = 0; a < mm.rows; a++) {
    for (let b = 0; b < mm.cols; b++) {
      if (!cells[a * mm.cols + b]) continue;
      water++;
      if (isLand(a - 1, b) || isLand(a + 1, b) || isLand(a, b - 1) || isLand(a, b + 1)) shore++;
    }
  }
  return { water, shore };
}
