// Liquid Glass for the web.
//
// A stage is a section with a canvas behind its content. Text that lies under the glass is laid
// out by the browser as usual, copied into a texture, and drawn by the canvas instead, so the
// glass can really bend it. Every element with `data-glass` becomes a piece of glass that follows
// the element on springs. Pieces that move close to each other flow together.
(() => {
  'use strict';

  const MAX = 10;

  const VERTEX = `#version 300 es
in vec2 a;
out vec2 v;
void main() { v = a * 0.5 + 0.5; gl_Position = vec4(a, 0.0, 1.0); }`;

  const COMMON = `#version 300 es
precision highp float;
precision highp int;
in vec2 v;
out vec4 o;
uniform vec2 uRes;

float hash(uvec2 q) {
  q = q * 1664525u + 1013904223u;
  q.x += q.y * 1664525u; q.y += q.x * 1664525u;
  q ^= q >> 16u;
  q.x += q.y * 1664525u; q.y += q.x * 1664525u;
  q ^= q >> 16u;
  return float(q.x) / 4294967295.0;
}
// Hides the steps of soft gradients.
vec3 dither(vec3 c) {
  uvec2 q = uvec2(gl_FragCoord.xy);
  return c + (hash(q) + hash(q + 71u) - 1.0) / 255.0;
}`;

  // The light of the page with the text on it.
  const SCENE = COMMON + `
uniform sampler2D uA, uB;
uniform float uTime, uDark, uSplit, uSeed;
uniform vec2 uFade;

float blob(vec2 q, vec2 c, vec2 r) { vec2 d = (q - c) / r; return exp(-dot(d, d)); }

vec3 light(vec2 q) {
  float t = uTime * 0.09 + uSeed * 2.4;
  vec2 a = vec2(0.10 + 0.07 * sin(t), 0.26 + 0.10 * cos(t * 1.3));
  vec2 b = vec2(0.86 + 0.06 * cos(t * 0.9), 0.12 + 0.08 * sin(t * 1.1));
  vec2 c = vec2(0.90 + 0.08 * sin(t * 0.7), 0.84 + 0.07 * cos(t));
  vec2 d = vec2(0.24 + 0.10 * cos(t * 0.8), 0.92 + 0.06 * sin(t * 1.2));
  if (mod(uSeed, 2.0) > 0.5) { a.x = 1.0 - a.x; b.x = 1.0 - b.x; c.x = 1.0 - c.x; d.x = 1.0 - d.x; }
  vec3 day = vec3(0.957, 0.965, 0.984);
  day = mix(day, vec3(0.56, 0.76, 1.00), 0.92 * blob(q, a, vec2(0.46, 0.52)));
  day = mix(day, vec3(0.66, 0.95, 0.84), 0.80 * blob(q, b, vec2(0.36, 0.42)));
  day = mix(day, vec3(0.80, 0.78, 1.00), 0.75 * blob(q, d, vec2(0.40, 0.36)));
  day = mix(day, vec3(1.00, 0.69, 0.66), 0.88 * blob(q, c, vec2(0.38, 0.42)));
  vec3 night = vec3(0.024, 0.031, 0.075);
  night = mix(night, vec3(0.09, 0.17, 0.58), 0.80 * blob(q, a, vec2(0.46, 0.52)));
  night = mix(night, vec3(0.03, 0.27, 0.36), 0.70 * blob(q, b, vec2(0.36, 0.42)));
  night = mix(night, vec3(0.27, 0.13, 0.56), 0.75 * blob(q, d, vec2(0.40, 0.36)));
  night = mix(night, vec3(0.74, 0.25, 0.30), 0.72 * blob(q, c, vec2(0.38, 0.42)));
  vec3 plain = mix(vec3(0.957, 0.965, 0.984), vec3(0.024, 0.031, 0.075), uDark);
  // The edges of a stage are the plain color of the page.
  float edge = mix(1.0, smoothstep(0.0, 0.24, q.y), uFade.x) * mix(1.0, smoothstep(1.0, 0.76, q.y), uFade.y);
  return mix(plain, mix(day, night, uDark), edge);
}

void main() {
  vec2 q = vec2(v.x, 1.0 - v.y);
  vec3 c = light(q);
  vec4 t = q.x * uRes.x < uSplit ? texture(uA, q) : texture(uB, q);
  o = vec4(dither(c * (1.0 - t.a) + t.rgb), 1.0);
}`;

  const BLUR = COMMON + `
uniform sampler2D uImage;
uniform vec2 uStep;
void main() {
  vec4 sum = texture(uImage, v) * 0.1964825501511404;
  sum += (texture(uImage, v + uStep * 1.411764705882353) + texture(uImage, v - uStep * 1.411764705882353)) * 0.2969069646728344;
  sum += (texture(uImage, v + uStep * 3.2941176470588234) + texture(uImage, v - uStep * 3.2941176470588234)) * 0.09447039785044732;
  sum += (texture(uImage, v + uStep * 5.176470588235294) + texture(uImage, v - uStep * 5.176470588235294)) * 0.010381362401148057;
  o = sum;
}`;

  const GLASS = COMMON + `
uniform sampler2D uScene, uSoft, uMarkMap;
uniform vec4 uBox[${MAX}];   // center, half size
uniform vec4 uKind[${MAX}];  // corner radius, frost, opacity, thickness
uniform vec4 uTint[${MAX}];  // color, amount
uniform int uCount;
uniform float uMerge, uDark, uPixel;
uniform vec2 uLight;
uniform vec4 uMark;          // center, size, presence

float box(vec2 p, vec4 b, float r) {
  vec2 q = abs(p - b.xy) - b.zw + r;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}
float smin(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / max(k, 0.0001);
  return min(a, b) - h * h * k * 0.25;
}
vec2 markUV(vec2 p) { return (p - uMark.xy) / uMark.z + 0.5; }
float mark(vec2 p) {
  vec2 q = markUV(p), c = clamp(q, 0.002, 0.998);
  return texture(uMarkMap, c).r * uMark.z + length(q - c) * uMark.z;
}
float map(vec2 p) {
  float d = 1e5;
  for (int i = 0; i < uCount; i++) d = smin(d, box(p, uBox[i], uKind[i].x), uMerge);
  if (uMark.w > 0.0) d = min(d, mark(p));
  return d;
}
vec3 scene(vec2 p, float soft) {
  vec2 q = clamp(vec2(p.x, uRes.y - p.y) / uRes, 0.001, 0.999);
  return mix(texture(uScene, q).rgb, texture(uSoft, q).rgb, soft);
}

void main() {
  vec2 p = vec2(v.x, 1.0 - v.y) * uRes;
  vec3 col = scene(p, 0.0);
  float d = map(p);
  if (d > 60.0) { o = vec4(col, 1.0); return; }

  // What this place is made of: a blend, as pieces can flow together.
  float total = 0.0, frost = 0.0, opacity = 0.0, thick = 0.0;
  vec4 tint = vec4(0.0);
  for (int i = 0; i < uCount; i++) {
    float w = exp(-max(box(p, uBox[i], uKind[i].x) - min(d, 0.0), 0.0) * 0.35) + 1e-6;
    total += w; frost += uKind[i].y * w; opacity += uKind[i].z * w; thick += uKind[i].w * w;
    tint += vec4(uTint[i].rgb * uTint[i].a, uTint[i].a) * w;
  }
  if (uCount > 0) { frost /= total; opacity /= total; thick /= total; tint /= total; }
  bool isMark = uMark.w > 0.0 && mark(p) <= d + 0.01;
  if (isMark) {
    vec2 q = markUV(p);
    vec3 blue = mix(vec3(0.36, 0.62, 1.0), vec3(0.10, 0.20, 0.95), smoothstep(0.2, 0.66, q.y));
    vec3 red = mix(vec3(1.0, 0.60, 0.42), vec3(1.0, 0.24, 0.38), smoothstep(0.62, 0.84, q.y));
    float below = texture(uMarkMap, clamp(q, 0.0, 1.0)).g;
    tint = vec4(mix(blue, red, smoothstep(0.42, 0.58, below)), mix(0.50, 0.62, below));
    tint.rgb *= tint.a;
    frost = 0.05; opacity = uMark.w; thick = uMark.z * 0.046;
  }

  // Shadow, only around the glass.
  float below = map(p - vec2(0.0, 12.0));
  float shade = exp(-pow(max(below, 0.0) / 24.0, 2.0)) * mix(0.13, 0.46, uDark) + exp(-max(d, 0.0) / 3.0) * mix(0.07, 0.2, uDark);
  vec3 shadow = mix(vec3(0.10, 0.18, 0.42), vec3(0.0), uDark);
  // Clear glass lets most of the light through.
  col = mix(col, shadow, shade * opacity * mix(0.45, 1.0, frost) * step(0.0, d));

  float cover = clamp(0.5 - d / uPixel, 0.0, 1.0) * opacity;
  if (cover > 0.0) {
    float e = max(uPixel, 0.6);
    vec2 g = vec2(map(p + vec2(e, 0.0)) - map(p - vec2(e, 0.0)), map(p + vec2(0.0, e)) - map(p - vec2(0.0, e)));
    float len = length(g);
    vec2 n = len > 1e-4 ? g / len : vec2(0.0);

    // The edge is a quarter of a circle: light bends the more, the steeper the surface is.
    float rim = 1.0 - clamp(-d / thick, 0.0, 1.0);
    float bend = 1.0 - sqrt(max(1.0 - rim * rim, 0.0));
    vec2 off = -n * bend * thick * (isMark ? 1.5 : 2.6);
    // Blue bends more than red.
    float split = 0.10;
    vec3 body;
    float soft = frost * (1.0 - 0.55 * smoothstep(0.35, 1.0, rim));
    body.r = scene(p + off * (1.0 - split), soft).r;
    body.g = scene(p + off, soft).g;
    body.b = scene(p + off * (1.0 + split), soft).b;
    // Colors get richer in glass.
    float grey = dot(body, vec3(0.2126, 0.7152, 0.0722));
    body = max(mix(vec3(grey), body, 1.0 + 0.35 * frost), 0.0);
    // The veil that keeps text on frosted glass readable.
    body = mix(body, mix(vec3(1.0), vec3(0.115, 0.125, 0.205), uDark), frost * mix(0.44, 0.46, uDark));
    body += uDark * frost * 0.035;
    if (tint.a > 0.0) {
      vec3 pure = tint.rgb / tint.a;
      body = mix(body, pure * (isMark ? mix(0.75, 1.25, grey) : 1.0), tint.a);
    }

    // Light on the edge: a thin line where it turns, brightest towards the light and opposite of it.
    float facing = dot(n, uLight);
    float glint = pow(max(facing, 0.0), 2.5) + 0.75 * pow(max(-facing, 0.0), 2.5);
    float line = smoothstep(1.5, 0.3, abs(d + 0.8));
    float glow = exp(d / (thick * 0.34));
    vec3 prism = 0.5 + 0.5 * cos(6.28318 * (vec3(0.0, 0.33, 0.67) + 0.16 * facing + 0.55 * rim + 0.1));
    float clear = 1.0 - frost;
    body += line * (mix(0.26, 0.14, uDark) + 0.85 * glint);
    body += glow * glint * (0.16 + 0.22 * clear) * mix(vec3(1.0), 0.45 + prism, 0.35 + 0.5 * clear);
    if (isMark) {
      // The mark is a round rod: light also runs along its middle.
      float height = sqrt(max(1.0 - rim * rim, 0.0));
      vec3 normal = normalize(vec3(n * rim, height + 0.05));
      vec3 lamp = normalize(vec3(uLight * 0.9, 0.75));
      body += pow(max(dot(normal, lamp), 0.0), 38.0) * 0.95;
      body += pow(max(dot(normal, normalize(vec3(-uLight, 0.45))), 0.0), 9.0) * 0.22 * (0.5 + prism);
    }
    col = mix(col, body, cover);
  }
  o = vec4(dither(col), 1.0);
}`;

  const still = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const night = matchMedia('(prefers-color-scheme: dark)');

  // MARK: - WebGL

  function program(gl, fragment) {
    const make = (type, source) => {
      const shader = gl.createShader(type);
      gl.shaderSource(shader, source);
      gl.compileShader(shader);
      if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(shader));
      return shader;
    };
    const result = gl.createProgram();
    gl.attachShader(result, make(gl.VERTEX_SHADER, VERTEX));
    gl.attachShader(result, make(gl.FRAGMENT_SHADER, fragment));
    gl.bindAttribLocation(result, 0, 'a');
    gl.linkProgram(result);
    if (!gl.getProgramParameter(result, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(result));
    const at = {};
    for (let i = gl.getProgramParameter(result, gl.ACTIVE_UNIFORMS); i--;) {
      const name = gl.getActiveUniform(result, i).name.replace('[0]', '');
      at[name] = gl.getUniformLocation(result, name);
    }
    return { id: result, at };
  }

  function texture(gl) {
    const id = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, id);
    for (const [key, value] of [
      [gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR],
      [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE],
    ]) gl.texParameteri(gl.TEXTURE_2D, key, value);
    return id;
  }

  function target(gl) {
    const image = texture(gl);
    const buffer = gl.createFramebuffer();
    return {
      image, buffer,
      size(width, height) {
        this.width = width;
        this.height = height;
        gl.bindTexture(gl.TEXTURE_2D, image);
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, width, height, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
        gl.bindFramebuffer(gl.FRAMEBUFFER, buffer);
        gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, image, 0);
      },
    };
  }

  // MARK: - The mark as a distance map

  let markMap;
  /// The strokes of Resources/AppIcon.icon on a field of 1024: distance to the edge of the
  /// closest stroke, and whether that is the wave below.
  function mark() {
    if (markMap) return markMap;
    const size = 256, half = 47;
    const blue = [], red = [];
    for (const x of [330, 648]) {
      for (let i = 0; i <= 72; i++) blue.push([x + 134 * Math.cos(i / 72 * 2 * Math.PI), 388 + 134 * Math.sin(i / 72 * 2 * Math.PI), i > 0]);
    }
    blue.push([786, 254, false], [786, 638, true]);
    red.push([786, 628, false], [786, 688, true]);
    const curves = [
      [786, 688, 786, 746, 766, 793, 726, 793], [726, 793, 646.5, 793.2, 628.8, 706.8, 549.3, 706.8],
      [549.3, 706.8, 469.8, 706.8, 452.2, 793.2, 372.7, 793.2], [372.7, 793.2, 293.2, 793.2, 275.5, 706.8, 196, 706.8],
    ];
    for (const [ax, ay, bx, by, cx, cy, dx, dy] of curves) {
      for (let i = 1; i <= 22; i++) {
        const t = i / 22, s = 1 - t;
        red.push([
          s * s * s * ax + 3 * s * s * t * bx + 3 * s * t * t * cx + t * t * t * dx,
          s * s * s * ay + 3 * s * s * t * by + 3 * s * t * t * cy + t * t * t * dy, true]);
      }
    }
    const distance = (points, x, y) => {
      let best = Infinity;
      for (let i = 1; i < points.length; i++) {
        if (!points[i][2]) continue;
        const [ax, ay] = points[i - 1], [bx, by] = points[i];
        const ux = bx - ax, uy = by - ay, wx = x - ax, wy = y - ay;
        const t = Math.min(Math.max((wx * ux + wy * uy) / (ux * ux + uy * uy || 1), 0), 1);
        best = Math.min(best, (wx - ux * t) ** 2 + (wy - uy * t) ** 2);
      }
      return Math.sqrt(best);
    };
    const data = new Float32Array(size * size * 2);
    for (let row = 0; row < size; row++) {
      for (let column = 0; column < size; column++) {
        const x = (column + 0.5) / size * 1024, y = (row + 0.5) / size * 1024;
        const a = distance(blue, x, y), b = distance(red, x, y);
        data.set([(Math.min(a, b) - half) / 1024, Math.min(Math.max(0.5 + (a - b) / 60, 0), 1)], (row * size + column) * 2);
      }
    }
    return markMap = { size, data };
  }

  // MARK: - Copying text from the page

  const ascents = new Map();
  function ascent(context, font) {
    if (!ascents.has(font)) ascents.set(font, context.measureText('x').fontBoundingBoxAscent);
    return ascents.get(font);
  }

  /// Draws what the glass can lie on: fills, corners, borders and text of simple elements.
  function copy(context, root, origin) {
    const range = document.createRange();
    const visit = (node, alpha, style, letters) => {
      if (node.nodeType === Node.TEXT_NODE) {
        const text = node.data;
        if (!text.trim()) return;
        const font = `${style.fontStyle} ${style.fontWeight} ${style.fontSize} ${style.fontFamily}`;
        context.font = font;
        context.fillStyle = style.color;
        context.globalAlpha = alpha;
        const up = ascent(context, font);
        for (const match of text.matchAll(letters ? /\S/gu : /\S+/g)) {
          range.setStart(node, match.index);
          range.setEnd(node, match.index + match[0].length);
          const box = range.getClientRects()[0];
          if (box) context.fillText(match[0], box.left - origin.left, box.top - origin.top + up);
        }
        return;
      }
      if (node.nodeType !== Node.ELEMENT_NODE) return;
      const own = getComputedStyle(node);
      if (own.display === 'none' || own.visibility === 'hidden') return;
      const seen = node === root ? alpha : alpha * Number(own.opacity);
      if (seen < 0.004) return;
      if (node.tagName === 'IMG') {
        picture(context, node, own, origin, seen);
        return;
      }
      const isFilled = !/, 0\)$|transparent/.test(own.backgroundColor);
      const border = parseFloat(own.borderTopWidth);
      if (isFilled || border) {
        context.globalAlpha = seen;
        for (const box of own.display === 'inline' ? node.getClientRects() : [node.getBoundingClientRect()]) {
          const x = box.left - origin.left, y = box.top - origin.top;
          const radius = Math.min(parseFloat(own.borderTopLeftRadius) || 0, box.height / 2, box.width / 2);
          if (node.dataset.shadow !== undefined) shade(context, own, x, y, box.width, box.height, radius);
          context.beginPath();
          context.roundRect(x, y, box.width, box.height, radius);
          if (isFilled) {
            context.fillStyle = own.backgroundColor;
            context.fill();
          }
          if (border) {
            context.strokeStyle = own.borderTopColor;
            context.lineWidth = border;
            context.stroke();
          }
        }
      }
      if (node.dataset.line) underline(context, node, own, origin, seen);
      for (const child of node.childNodes) visit(child, seen, own, letters || node.dataset.letters !== undefined);
    };
    visit(root, 1, getComputedStyle(root), false);
  }

  /// A shadow around the current path, and nothing under it: windows let light through.
  function shade(context, style, x, y, width, height, radius) {
    context.save();
    context.beginPath();
    context.rect(x - 200, y - 200, width + 400, height + 400);
    context.roundRect(x, y, width, height, radius);
    context.clip('evenodd');
    context.shadowColor = style.getPropertyValue('--shadow');
    context.shadowBlur = 60 * context.scaleBy;
    context.shadowOffsetY = 24 * context.scaleBy;
    context.fillStyle = '#000';
    context.beginPath();
    context.roundRect(x, y, width, height, radius);
    context.fill();
    context.restore();
  }

  /// Like `object-fit: cover`.
  function picture(context, node, style, origin, alpha) {
    if (!node.complete || !node.naturalWidth) return;
    const box = node.getBoundingClientRect(), x = box.left - origin.left, y = box.top - origin.top;
    const scale = Math.max(box.width / node.naturalWidth, box.height / node.naturalHeight);
    const width = box.width / scale, height = box.height / scale;
    const radius = parseFloat(style.borderTopLeftRadius) || 0;
    context.globalAlpha = alpha;
    shade(context, style, x, y, box.width, box.height, radius);
    context.save();
    context.beginPath();
    context.roundRect(x, y, box.width, box.height, radius);
    context.clip();
    context.drawImage(node, (node.naturalWidth - width) / 2, (node.naturalHeight - height) / 2, width, height, x, y, box.width, box.height);
    context.restore();
  }

  /// `data-line="0…1"` draws that much of a line under the element: straight as in the app, or as
  /// the wave of the logo with `data-wave`.
  function underline(context, node, style, origin, alpha) {
    const part = Number(node.dataset.line);
    if (!part) return;
    const boxes = node.getClientRects();
    const box = boxes[boxes.length - 1];
    if (!box) return;
    const size = parseFloat(style.fontSize), isWave = node.dataset.wave !== undefined;
    const weight = isWave ? size * 0.052 : Math.max(size * 0.07, 2.5);
    const left = box.left - origin.left + weight / 2, width = (box.width - weight) * part;
    const y = box.top - origin.top + ascent(context, `${style.fontStyle} ${style.fontWeight} ${style.fontSize} ${style.fontFamily}`) + size * (isWave ? 0.15 : 0.14);
    context.globalAlpha = alpha;
    context.strokeStyle = style.getPropertyValue('--line');
    context.lineWidth = weight;
    context.lineCap = context.lineJoin = 'round';
    context.beginPath();
    context.moveTo(left, y);
    if (isWave) {
      const period = box.width / Math.max(Math.round(box.width / (size * 0.36)), 1);
      for (let x = 0; x <= width; x += 1.5) context.lineTo(left + x, y + Math.sin(x / period * 2 * Math.PI) * size * 0.032);
    } else {
      context.lineTo(left + width, y);
    }
    context.stroke();
  }

  // MARK: - Stage

  const stages = [];
  const stop = Symbol('stop');
  const pointer = { x: innerWidth * 0.3, y: 0, moved: false };
  addEventListener('pointermove', (event) => {
    pointer.x = event.clientX;
    pointer.y = event.clientY;
    pointer.moved = event.pointerType === 'mouse';
  }, { passive: true });

  class Stage {
    constructor(element, { fade = [1, 1], thickness = 15 } = {}) {
      this.element = element;
      this.canvas = element.querySelector('canvas');
      this.layers = [...element.querySelectorAll('[data-under]')];
      this.fade = fade;
      this.thickness = thickness;
      this.seed = stages.length;
      this.split = 1e6;
      this.merge = 0;
      this.mark = null;
      this.time = this.seed * 7;
      this.clock = 0;
      this.quality = 1;
      this.slow = 0;
      this.waits = [];
      this.turn = 0;
      this.isDirty = true;
      this.dirtyUntil = 0;
      this.isVisible = false;
      this.dark = night.matches ? 1 : 0;
      this.light = [-0.6, -0.8];
      this.pieces = [...element.querySelectorAll('[data-glass]')].map((node) => ({
        node, isOn: node.dataset.glass !== 'off', isFixed: node.dataset.follow === undefined, isPlaced: false,
        now: [0, 0, 0, 0], speed: [0, 0, 0, 0], shift: [0, 0], opacity: node.dataset.glass === 'off' ? 0 : 1, radius: 0,
        tint: node.dataset.tint ? node.dataset.tint.split(' ').map(Number) : [0, 0, 0, 0],
      }));
      stages.push(this);
      new IntersectionObserver(([entry]) => {
        this.isVisible = entry.isIntersecting;
        if (this.isVisible && !this.gl && !this.hasFailed) this.start();
      }, { rootMargin: '120px' }).observe(element);
      new ResizeObserver(() => this.touch()).observe(element);
    }

    // The canvas is made when the stage first comes near the screen.
    start() {
      try {
        const gl = this.canvas.getContext('webgl2', { alpha: false, antialias: false, powerPreference: 'high-performance' });
        if (!gl) throw new Error('WebGL 2 is not available');
        this.gl = gl;
        this.programs = { scene: program(gl, SCENE), blur: program(gl, BLUR), glass: program(gl, GLASS) };
        gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
        gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
        gl.enableVertexAttribArray(0);
        gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
        this.scene = target(gl);
        this.soft = [target(gl), target(gl)];
        this.text = [0, 1].map(() => ({ image: texture(gl), context: document.createElement('canvas').getContext('2d') }));
        this.markImage = texture(gl);
        if (this.mark) {
          const { size, data } = mark();
          gl.texImage2D(gl.TEXTURE_2D, 0, gl.RG16F, size, size, 0, gl.RG, gl.FLOAT, data);
        }
        this.canvas.addEventListener('webglcontextlost', () => this.fail(), { once: true });
        this.element.classList.add('has-glass');
        this.touch();
      } catch (error) {
        console.warn(error);
        this.fail();
      }
    }

    /// Without WebGL the page shows the text itself and glass made of CSS.
    fail() {
      this.gl = null;
      this.hasFailed = true;
      this.element.classList.remove('has-glass');
      this.element.classList.add('no-glass');
    }

    touch(milliseconds = 0) {
      this.isDirty = true;
      this.dirtyUntil = Math.max(this.dirtyUntil, performance.now() + milliseconds);
    }

    piece(node) { return this.pieces.find((piece) => piece.node === node); }

    /// Lets glass grow out of a place, given in the coordinates of the stage.
    show(nodes, from) {
      for (const node of nodes) {
        const piece = this.piece(node);
        piece.isOn = true;
        if (from) {
          piece.now = [...from];
          piece.speed = [0, 0, 0, 0];
          piece.isPlaced = true;
        }
      }
    }

    hide(nodes, into) {
      for (const node of nodes) {
        const piece = this.piece(node);
        piece.isOn = false;
        piece.into = into;
      }
    }

    /// Where something is on the stage: center and half size.
    place(node) {
      const box = node.getBoundingClientRect(), origin = this.element.getBoundingClientRect();
      return [box.left - origin.left + box.width / 2, box.top - origin.top + box.height / 2, box.width / 2, box.height / 2];
    }

    // MARK: Time

    /// Runs a story from the start and ends the one before.
    async play(story) {
      const turn = ++this.turn;
      this.waits.forEach((wait) => wait.reject(stop));
      this.waits = [];
      try {
        await story((milliseconds) => new Promise((resolve, reject) => {
          if (turn !== this.turn) return reject(stop);
          this.waits.push({ at: this.clock + (still ? Math.min(milliseconds, 1) : milliseconds), resolve, reject });
        }));
      } catch (error) {
        if (error !== stop) throw error;
      }
    }

    /// Called for every frame while the stage is on screen, so its time stands still otherwise.
    step(seconds) {
      this.clock += seconds * 1000;
      const due = this.waits.filter((wait) => wait.at <= this.clock);
      if (due.length) {
        this.waits = this.waits.filter((wait) => wait.at > this.clock);
        due.forEach((wait) => wait.resolve());
      }
      if (this.onStep) this.onStep(seconds);
      if (!this.gl) return;
      if (!still) this.time += seconds;
      this.move(seconds);
      this.draw();
    }

    move(seconds) {
      const origin = this.element.getBoundingClientRect();
      const ease = 1 - Math.exp(-seconds * 6);
      this.dark += ((night.matches ? 1 : 0) - this.dark) * ease;
      const angle = pointer.moved
        ? Math.atan2(pointer.y - origin.top - origin.height * 0.55, pointer.x - origin.left - origin.width / 2)
        : -2.2 + Math.sin(this.time * 0.35) * 0.7;
      this.light[0] += (Math.cos(angle) - this.light[0]) * ease * 0.6;
      this.light[1] += (Math.sin(angle) - this.light[1]) * ease * 0.6;

      // First everything is measured, then everything is moved.
      const goals = this.pieces.map((piece) => {
        if (!piece.isOn && piece.opacity < 0.01) return null;
        piece.radius = parseFloat(getComputedStyle(piece.node).borderTopLeftRadius) || 0;
        const [x, y, w, h] = this.place(piece.node);
        return [x - piece.shift[0], y - piece.shift[1], w, h];
      });
      let isMoving = false;
      this.pieces.forEach((piece, index) => {
        piece.opacity += ((piece.isOn ? 1 : 0) - piece.opacity) * (1 - Math.exp(-seconds * (piece.isOn ? 26 : 13)));
        const home = goals[index];
        if (!home || (!piece.isOn && piece.opacity < 0.01)) {
          piece.opacity = 0;
          piece.isPlaced = false;
          this.carry(piece, 0, 0);
          return;
        }
        const goal = !piece.isOn && piece.into ? piece.into : home;
        const { tint } = piece.node.dataset;
        if (tint) tint.split(' ').forEach((value, i) => { piece.tint[i] += (value - piece.tint[i]) * (still ? 1 : 1 - Math.exp(-seconds * 14)); });
        if (piece.isFixed || !piece.isPlaced || still) {
          piece.now = goal;
          piece.speed = [0, 0, 0, 0];
          piece.isPlaced = true;
          return;
        }
        // Small steps, or the springs would blow up after a slow frame.
        for (let left = seconds; left > 0; left -= 1 / 120) {
          const step = Math.min(left, 1 / 120);
          for (let i = 0; i < 4; i++) {
            piece.speed[i] += ((goal[i] - piece.now[i]) * 260 - piece.speed[i] * 25) * step;
            piece.now[i] += piece.speed[i] * step;
          }
        }
        isMoving = isMoving || goal.some((value, i) => Math.abs(value - piece.now[i]) > 1.5);
        const [x, y, w, h] = piece.now;
        this.carry(piece, x - w - home[0] + home[2], y - h - home[1] + home[3]);
      });
      // Glass in motion is liquid, glass at rest keeps its shape.
      this.merge += ((isMoving ? 34 : 0) - this.merge) * (1 - Math.exp(-seconds * (isMoving ? 30 : 9)));
    }

    /// Keeps the content of a piece at the corner of its glass.
    carry(piece, x, y) {
      if (Math.abs(x) + Math.abs(y) < 0.1) x = y = 0;
      if (piece.shift[0] === x && piece.shift[1] === y) return;
      piece.shift = [x, y];
      piece.node.style.translate = x || y ? `${x}px ${y}px` : '';
    }

    // MARK: Drawing

    fit() {
      const box = this.element.getBoundingClientRect();
      const wanted = Math.min(devicePixelRatio || 1, 2) * this.quality;
      const scale = Math.min(wanted, Math.sqrt(4.6e6 / (box.width * box.height)));
      const width = Math.max(Math.round(box.width * scale), 1), height = Math.max(Math.round(box.height * scale), 1);
      this.size = [box.width, box.height];
      if (this.canvas.width === width && this.canvas.height === height && this.scale) return;
      this.scale = width / box.width;
      this.canvas.width = width;
      this.canvas.height = height;
      this.scene.size(width, height);
      this.soft.forEach((soft) => soft.size(Math.ceil(width / this.scale / 2), Math.ceil(height / this.scale / 2)));
    }

    write() {
      const { gl } = this, origin = this.element.getBoundingClientRect();
      gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, true);
      this.text.forEach(({ image, context }, index) => {
        const root = this.layers[index];
        if (index && !root) return;
        const { canvas } = context;
        if (canvas.width !== this.canvas.width || canvas.height !== this.canvas.height) {
          canvas.width = this.canvas.width;
          canvas.height = this.canvas.height;
        }
        context.setTransform(1, 0, 0, 1, 0, 0);
        context.clearRect(0, 0, canvas.width, canvas.height);
        context.setTransform(this.scale, 0, 0, this.scale, 0, 0);
        context.scaleBy = this.scale;
        context.textBaseline = 'alphabetic';
        if (this.paint) this.paint(context, this.size);
        if (root) copy(context, root, origin);
        if (this.paintOver) this.paintOver(context, this.size);
        gl.bindTexture(gl.TEXTURE_2D, image);
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, canvas);
      });
      gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false);
    }

    draw() {
      const { gl } = this;
      if (this.isDirty) {
        this.fit();
        this.write();
        this.isDirty = performance.now() < this.dirtyUntil;
      }
      const pass = ({ id, at }, output, images, values) => {
        gl.useProgram(id);
        gl.bindFramebuffer(gl.FRAMEBUFFER, output ? output.buffer : null);
        gl.viewport(0, 0, output ? output.width : this.canvas.width, output ? output.height : this.canvas.height);
        Object.entries(images).forEach(([name, image], unit) => {
          gl.activeTexture(gl.TEXTURE0 + unit);
          gl.bindTexture(gl.TEXTURE_2D, image);
          gl.uniform1i(at[name], unit);
        });
        gl.activeTexture(gl.TEXTURE0);
        for (const [name, value] of Object.entries(values)) {
          if (at[name] === undefined) continue;
          if (value.length === undefined) gl.uniform1f(at[name], value);
          else if (value.length === 2) gl.uniform2fv(at[name], value);
          else gl.uniform4fv(at[name], value);
        }
        gl.drawArrays(gl.TRIANGLES, 0, 3);
      };
      const { scene, blur, glass } = this.programs;
      const [width, height] = this.size;
      pass(scene, this.scene, { uA: this.text[0].image, uB: this.text[this.layers[1] ? 1 : 0].image }, {
        uRes: this.size, uTime: this.time, uDark: this.dark, uSplit: this.split, uSeed: this.seed, uFade: this.fade,
      });
      const [first, second] = this.soft;
      for (const [index, radius] of [1.2, 2.4, 4].entries()) {
        pass(blur, first, { uImage: index ? second.image : this.scene.image }, { uStep: [radius * 2 / width, 0] });
        pass(blur, second, { uImage: first.image }, { uStep: [0, radius * 2 / height] });
      }
      const pieces = this.pieces.filter((piece) => piece.opacity > 0).slice(0, MAX);
      const boxes = new Float32Array(MAX * 4), kinds = new Float32Array(MAX * 4), tints = new Float32Array(MAX * 4);
      pieces.forEach((piece, i) => {
        const [x, y, w, h] = piece.now, data = piece.node.dataset;
        const half = Math.max(Math.min(w, h), 1);
        boxes.set([x, y, Math.max(w, 1), Math.max(h, 1)], i * 4);
        kinds.set([Math.min(piece.radius, half), Number(data.frost ?? 1), piece.opacity, Math.min(Number(data.thickness ?? this.thickness), half)], i * 4);
        tints.set(piece.tint, i * 4);
      });
      gl.useProgram(glass.id);
      gl.uniform1i(glass.at.uCount, pieces.length);
      pass(glass, null, { uScene: this.scene.image, uSoft: second.image, uMarkMap: this.markImage }, {
        uRes: this.size, uBox: boxes, uKind: kinds, uTint: tints, uMerge: this.merge, uDark: this.dark,
        uPixel: 1 / this.scale, uLight: this.light, uMark: this.mark ?? [0, 0, 1, 0],
      });
    }

    /// Fewer pixels instead of a stutter.
    watch(milliseconds) {
      this.slow = Math.max(this.slow + (milliseconds > 26 ? 1 : -0.5), 0);
      if (this.slow > 45 && this.quality > 0.5) {
        this.quality *= 0.75;
        this.slow = 0;
        this.touch();
      }
    }
  }

  let last = performance.now();
  requestAnimationFrame(function frame(now) {
    const milliseconds = now - last;
    last = now;
    for (const stage of stages) {
      if (!stage.isVisible) continue;
      stage.step(Math.min(milliseconds, 50) / 1000);
      if (stage.gl) stage.watch(milliseconds);
    }
    requestAnimationFrame(frame);
  });
  night.addEventListener('change', () => stages.forEach((stage) => stage.touch(600)));
  document.fonts?.ready.then(() => stages.forEach((stage) => stage.touch()));

  window.OpenGrammar = { Stage, still, pointer, stages };
})();
