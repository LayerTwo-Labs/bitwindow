/** The height of the transaction diagram, in pixels. */
export const diagramHeight = 300;

/** The most inputs and the most outputs that the diagram draws. */
export const diagramMaxLines = 8;

const pad = 16;
const knotWidth = 80;
const knotHeight = 60;

/** A cubic curve from (x0, y0) to (x3, y3). */
export type Curve = { x0: number; y0: number; x1: number; y1: number; x2: number; y2: number; x3: number; y3: number };

/** What the pointer is over: an input, an output or the fee. */
export type DiagramHover = { kind: 'input'; index: number } | { kind: 'output'; index: number } | { kind: 'fee' };

/** The width of the line of an amount: 2 to 50 pixels by its part of the total input. */
export function strokeWidth(valueSats: number, totalInputSats: number): number {
  if (totalInputSats === 0) {
    return 3;
  }
  return Math.min(50, Math.max(2, (valueSats / totalInputSats) * 120));
}

/** The left, right, top and bottom of the knot in the middle. */
export function knot(width: number, height: number) {
  const cx = width / 2;
  const cy = height / 2;
  return { left: cx - knotWidth / 2, right: cx + knotWidth / 2, top: cy - knotHeight / 2, bottom: cy + knotHeight / 2, cx, cy };
}

function lineY(index: number, count: number, height: number): number {
  return pad + ((height - pad * 2) / (count + 1)) * (index + 1);
}

/** The curve of input index of count, into the knot. */
export function inputCurve(index: number, count: number, width: number, height: number): Curve {
  const k = knot(width, height);
  const y = lineY(index, count, height);
  return { x0: pad, y0: y, x1: k.left * 0.6, y1: y, x2: k.left * 0.8, y2: k.cy, x3: k.left, y3: k.cy };
}

/** The curve of output index of count, out of the knot. */
export function outputCurve(index: number, count: number, width: number, height: number): Curve {
  const k = knot(width, height);
  const y = lineY(index, count, height);
  return {
    x0: k.right,
    y0: k.cy,
    x1: k.right + (width - k.right) * 0.2,
    y1: k.cy,
    x2: k.right + (width - k.right) * 0.4,
    y2: y,
    x3: width - pad,
    y3: y,
  };
}

/** The SVG path of a curve. */
export function curvePath(c: Curve): string {
  return `M ${c.x0} ${c.y0} C ${c.x1} ${c.y1} ${c.x2} ${c.y2} ${c.x3} ${c.y3}`;
}

function near(c: Curve, x: number, y: number, radius: number): boolean {
  for (let t = 0; t <= 1; t += 0.02) {
    const m = 1 - t;
    const px = m * m * m * c.x0 + 3 * m * m * t * c.x1 + 3 * m * t * t * c.x2 + t * t * t * c.x3;
    const py = m * m * m * c.y0 + 3 * m * m * t * c.y1 + 3 * m * t * t * c.y2 + t * t * t * c.y3;
    if ((x - px) ** 2 + (y - py) ** 2 < radius * radius) {
      return true;
    }
  }
  return false;
}

/** The part of the diagram at (x, y), or null. Thin lines take a hit within 8 pixels. */
export function diagramHit(
  x: number,
  y: number,
  width: number,
  height: number,
  inputs: number[],
  outputs: number[],
  totalInputSats: number,
): DiagramHover | null {
  const k = knot(width, height);
  const inKnot = x >= k.left && x <= k.right && y >= k.top && y <= k.bottom;
  const inFee = x >= k.cx - 10 && x <= k.cx + 10 && y > k.bottom && y <= k.bottom + 30;
  if (inKnot || inFee) {
    return { kind: 'fee' };
  }
  const radius = (sats: number) => Math.min(30, Math.max(8, strokeWidth(sats, totalInputSats) / 2));
  for (let i = 0; i < inputs.length; i++) {
    if (near(inputCurve(i, inputs.length, width, height), x, y, radius(inputs[i]))) {
      return { kind: 'input', index: i };
    }
  }
  for (let i = 0; i < outputs.length; i++) {
    if (near(outputCurve(i, outputs.length, width, height), x, y, radius(outputs[i]))) {
      return { kind: 'output', index: i };
    }
  }
  return null;
}

/** "bc1qxy2k...x0wlh", or "???" for no address. */
export function diagramAddress(address: string): string {
  if (address === '') {
    return '???';
  }
  return address.length <= 16 ? address : `${address.slice(0, 8)}...${address.slice(-6)}`;
}

function isControl(code: number): boolean {
  return (code < 0x20 && code !== 0x09 && code !== 0x0a && code !== 0x0d) || (code >= 0x7f && code < 0xa0);
}

function pushedData(script: Uint8Array): number[] | null {
  const data: number[] = [];
  let at = 0;
  while (at < script.length) {
    const opcode = script[at++];
    const lengthBytes = opcode <= 0x4b ? 0 : opcode === 0x4c ? 1 : opcode === 0x4d ? 2 : opcode === 0x4e ? 4 : -1;
    if (lengthBytes < 0 || at + lengthBytes > script.length) {
      return null;
    }
    let length = lengthBytes === 0 ? opcode : 0;
    for (let i = 0; i < lengthBytes; i++) {
      length |= script[at + i] << (8 * i);
    }
    at += lengthBytes;
    if (at + length > script.length) {
      return null;
    }
    data.push(...script.slice(at, at + length));
    at += length;
  }
  return data;
}

/** The data an OP_RETURN script carries: its text, or its hex when it is not text. */
export function opReturnText(scriptHex: string): string {
  if (scriptHex.length % 2 !== 0 || !/^[0-9a-fA-F]*$/.test(scriptHex)) {
    return scriptHex;
  }
  const script = Uint8Array.from(scriptHex.match(/../g) ?? [], (b) => Number.parseInt(b, 16));
  if (script.length === 0 || script[0] !== 0x6a) {
    return scriptHex;
  }
  const data = pushedData(script.slice(1));
  if (data === null) {
    return scriptHex.slice(2);
  }
  try {
    const text = new TextDecoder('utf-8', { fatal: true }).decode(Uint8Array.from(data));
    if (![...text].some((c) => isControl(c.codePointAt(0) ?? 0))) {
      return text;
    }
  } catch {
    // Not text.
  }
  return data.map((b) => b.toString(16).padStart(2, '0')).join('');
}
