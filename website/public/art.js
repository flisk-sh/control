// The light behind the windows: a sound wave seen through ribbed glass. It swells while the panel listens.
// Plain WebGL, no library. Without WebGL the picture set in site.css stays.
window.fliskArt = (canvas, options = {}) => {
  const gl = canvas.getContext('webgl', { antialias: false, alpha: false, preserveDrawingBuffer: !!options.keep });
  if (!gl) return null;
  const vertex = 'attribute vec2 p; void main() { gl_Position = vec4(p, 0.0, 1.0); }';
  const fragment = `precision highp float;
uniform vec2 size; uniform float time, voice, ribs, from;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
vec3 ramp(float t) {
  vec3 c = vec3(0.957, 0.980, 0.965);
  c = mix(c, vec3(0.985, 0.975, 0.780), smoothstep(0.00, 0.22, t));
  c = mix(c, vec3(0.640, 0.925, 0.690), smoothstep(0.16, 0.42, t));
  c = mix(c, vec3(0.180, 0.720, 0.500), smoothstep(0.38, 0.66, t));
  c = mix(c, vec3(0.030, 0.400, 0.330), smoothstep(0.62, 0.88, t));
  c = mix(c, vec3(0.015, 0.190, 0.180), smoothstep(0.86, 1.15, t));
  return c;
}
float wave(float x) {
  float w = 0.55 * sin(x * 3.1 + time * 0.23) + 0.30 * sin(x * 6.7 - time * 0.31 + 1.3) + 0.15 * sin(x * 13.0 + time * 0.47);
  float talk = sin(x * 21.0 - time * 3.1) * sin(x * 8.0 + time * 1.7);
  return w * 0.16 + talk * voice * 0.10;
}
void main() {
  vec2 uv = gl_FragCoord.xy / size;
  float a = size.x / size.y;
  float rib = uv.x * ribs;
  float f = fract(rib);
  float bend = (f - 0.5);
  float x = (floor(rib) + 0.5 + bend * 2.6) / ribs;          // each rib is a lens: it shows more than its width
  float rise = mix(0.20, 1.04, smoothstep(from, 1.0, x)) + wave(x * min(a, 1.8)) + 0.05 * voice;
  float t = (rise - uv.y) / max(rise, 0.25);
  t = t * 1.12 + 0.05 * sin(f * 3.14159);
  vec3 c = ramp(clamp(t, 0.0, 1.15));
  float lit = smoothstep(0.02, 0.35, t);
  c += lit * 0.10 * smoothstep(0.55, 0.0, f) * (1.0 - f);     // the bright edge of a rib
  c -= lit * 0.10 * smoothstep(0.70, 1.0, f);                 // and its shade
  c += (hash(gl_FragCoord.xy) - 0.5) * 0.022;
  gl_FragColor = vec4(c, 1.0);
}`;
  const make = (type, source) => { const s = gl.createShader(type); gl.shaderSource(s, source); gl.compileShader(s); return s; };
  const program = gl.createProgram();
  gl.attachShader(program, make(gl.VERTEX_SHADER, vertex));
  gl.attachShader(program, make(gl.FRAGMENT_SHADER, fragment));
  gl.linkProgram(program);
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) { console.warn(gl.getProgramInfoLog(program)); return null; }
  gl.useProgram(program);
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  const p = gl.getAttribLocation(program, 'p');
  gl.enableVertexAttribArray(p);
  gl.vertexAttribPointer(p, 2, gl.FLOAT, false, 0, 0);
  const u = (name) => gl.getUniformLocation(program, name);
  const at = { size: u('size'), time: u('time'), voice: u('voice'), ribs: u('ribs'), from: u('from') };
  return (time, voice) => {
    const wide = options.width || canvas.clientWidth, high = options.height || canvas.clientHeight;
    if (canvas.width !== wide || canvas.height !== high) { canvas.width = wide; canvas.height = high; }
    gl.viewport(0, 0, wide, high);
    gl.uniform2f(at.size, wide, high);
    gl.uniform1f(at.time, time);
    gl.uniform1f(at.voice, voice);
    gl.uniform1f(at.ribs, options.ribs || Math.max(9, Math.round(wide / 56)));
    gl.uniform1f(at.from, options.from ?? (wide < 1000 ? -0.6 : 0.12));
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  };
};
