import {isLandTile} from './water_grid.mjs';

const LIU_FIRST_GATE_PASSAGES = {
  // Cell centres follow the axes of the front apertures through both wall
  // faces. At the south/west openings the old gate entity is one tile off-axis.
  '13/173': {width: 34.760093001277376, cells: [[13, 172], [13, 173], [14, 174]]},
  '32/175': {width: 66, cells: [[32, 173], [32, 174], [33, 174], [31, 175],
    [32, 175], [33, 175], [32, 176], [33, 176], [32, 177]]},
  '33/213': {width: 34.760093001277376, cells: [[33, 209], [34, 210], [34, 211]]},
  '13/214': {width: 34.760093001277376, cells: [[13, 210], [12, 211], [12, 212]]},
};

// In the diamond lattice u and v follow the two wall directions. The MED
// footing of a near-facing gate sits two half-rows below the arch. Opening a
// 3x3 block in staggered (A,B) space left an S-shaped slit for single bodies.
// Open the three wall layers along the actual wall normal instead.
function wallPassage(mm, gate) {
  function at(u, v) {
    const b = gate.B + u - v;
    const a = Math.floor((2 * gate.A + (gate.B & 1) + u + v) / 2);
    if (a < 0 || b < 0 || a >= mm.rows || b >= mm.cols) return null;
    return [a,b];
  }
  const hasStructure = (u,v) => {
    const cell = at(u,v);
    return cell && [1,2].some(layer => mm.layers[layer][cell[0]][cell[1]] !== 0xffff);
  };
  const near = gate.unit === 16
    ? hasStructure(0,2) && !hasStructure(0,-1)
    : hasStructure(-2,0) && !hasStructure(1,0);
  const cells = [];
  for (let u = -1; u <= 1; u++) {
    for (let v = -1; v <= 1; v++) {
      const cell = at(u - Number(near),v + Number(near));
      if (!cell) return null;
      const ground = mm.layers[0][cell[0]][cell[1]];
      if (!isLandTile(ground)) return null;
      cells.push(cell);
    }
  }
  return {width:66, cells:cells.sort(([a,b],[c,d])=>b-d || a-c)};
}

export function buildNavigation(mm, objects, mapId = '') {
  const terrainWalk = new Array(mm.rows * mm.cols).fill(1);
  // 放置用（**建造**）：与移动同底线（结构物上都不能走也不能建）。
  const walk = new Array(mm.rows * mm.cols).fill(1);
  for (let a = 0; a < mm.rows; a++) {
    for (let b = 0; b < mm.cols; b++) {
      const t0 = mm.layers[0][a][b];
      let passable = isLandTile(t0);
      if (passable) {
        for (let L = 1; L < 3; L++) {
          if (mm.layers[L][a][b] !== 0xffff) { passable = false; break; } // 崖壁/栅栏/城墙
        }
      }
      terrainWalk[a * mm.cols + b] = passable ? 1 : 0;
      walk[a * mm.cols + b] = passable ? 1 : 0;
    }
  }
  // ---------- 1c. 城门的基础通道（运行时 nav/automatic_gates 控制开闭） ----------
  // 城门（unit 16/17）= 拱门通道：锚格 3×3 内、L0 类 ∈ {f,8,9} 的地形封格打开；
  // 城墙其余段、栅栏、崖壁照旧阻挡。运行时 nav.rebuild_buildings 同步跳过城门占地。
  // 有明确通道的城门按烘焙后的位置逐格打开；其余地图沿用默认占格。
  let gateOpen = 0;
  const gatePassages = {};
  for (const ob of objects) {
    if (ob.unit !== 16 && ob.unit !== 17) continue;
    const key = `${ob.A}/${ob.B}`;
    if (mapId.toLowerCase() === 'chibil1' && Object.hasOwn(LIU_FIRST_GATE_PASSAGES, key)) {
      gatePassages[key] = LIU_FIRST_GATE_PASSAGES[key];
      continue;
    }
    const passage = wallPassage(mm, ob);
    if (passage) {
      gatePassages[key] = passage;
      continue;
    }
    for (let da = -1; da <= 1; da++) {
      for (let db = -1; db <= 1; db++) {
        const a = ob.A + da, b = ob.B + db;
        if (a < 0 || b < 0 || a >= mm.rows || b >= mm.cols) continue;
        const t0 = mm.layers[0][a][b];
        if (!isLandTile(t0)) continue;
        const i2 = a * mm.cols + b;
        if (!terrainWalk[i2]) gateOpen++;
        terrainWalk[i2] = 1;
        walk[i2] = 1;
      }
    }
  }

  for (const {cells} of Object.values(gatePassages)) {
    for (const [a, b] of cells) {
      const index = a * mm.cols + b;
      if (!terrainWalk[index]) gateOpen++;
      terrainWalk[index] = 1;
      walk[index] = 1;
    }
  }

  // static buildings block their cell too
  for (const ob of objects) {
    if (ob.unit <= 26) walk[ob.A * mm.cols + ob.B] = 0;
  }

  // ---------- 1d. 地形饰物表（OTHER 帧 7 树/粮；原版 FUN_00444960）----------
  // 供运行时采集：树=木、粮堆=粮。相位 = (class&3)*2 + (class∈8..0xB?1:0)。
  // 相位 0 = 松树（木）、2 = 粮堆（粮）；104（相位 4）全库仅 1 格。
  const decor = [];
  for (let a = 0; a < mm.rows; a++) {
    for (let b = 0; b < mm.cols; b++) {
      const t0 = mm.layers[0][a][b];
      if (t0 === 0xffff) continue;
      const cls = (t0 >> 12) & 0xf;
      if (cls === 0xf) continue;
      const phase = (cls & 3) * 2 + ((cls >= 8 && cls <= 0xb) ? 1 : 0);
      if (phase > 5) continue;
      decor.push([a, b, phase]);
    }
  }


  return {terrainWalk, walk, decor, gateOpen, gatePassages};
}
