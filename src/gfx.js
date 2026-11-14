// Rendering quality: post-processing chain, reflections, surface relief, the torch's beam pattern,
// and a quality governor that steps effects down if the frame rate can't keep up.
import * as THREE from 'three';
import { EffectComposer } from 'three/addons/postprocessing/EffectComposer.js';
import { RenderPass } from 'three/addons/postprocessing/RenderPass.js';
import { UnrealBloomPass } from 'three/addons/postprocessing/UnrealBloomPass.js';
import { GTAOPass } from 'three/addons/postprocessing/GTAOPass.js';
import { ShaderPass } from 'three/addons/postprocessing/ShaderPass.js';
import { OutputPass } from 'three/addons/postprocessing/OutputPass.js';

// Ambient occlusion that ignores glass, glows, light shafts and other see-through things,
// rendered at half resolution (the denoiser hides it) to keep the cost down.
class SoftAO extends GTAOPass {
  overrideVisibility() {
    const cache = this._visibilityCache;
    this.scene.traverse((o) => {
      cache.set(o, o.visible);
      if (o.isPoints || o.isLine || o.isSprite || o.userData.noAO) { o.visible = false; return; }
      const m = o.material;
      if (m && !Array.isArray(m) && (m.transparent || m.blending === THREE.AdditiveBlending || m.isShaderMaterial || m.isMeshBasicMaterial)) o.visible = false;
    });
  }
  setSize(w, h) { super.setSize(Math.max(1, Math.round(w * this.scaleRes)), Math.max(1, Math.round(h * this.scaleRes))); }
}
SoftAO.prototype.scaleRes = 0.5;

// Colour grade, after tone mapping (display space): gentle S-curve, cool shadows / warm
// highlights, a touch of saturation, faint chromatic fringing toward the corners.
const GradeShader = {
  uniforms: { tDiffuse: { value: null }, amount: { value: 1 }, aberration: { value: 0.0016 }, danger: { value: 0 } },
  vertexShader: `varying vec2 vUv; void main(){ vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }`,
  fragmentShader: `
    uniform sampler2D tDiffuse; uniform float amount, aberration, danger; varying vec2 vUv;
    void main(){
      vec2 d = vUv - 0.5; float r2 = dot(d, d);
      float ab = aberration * (1.0 + danger * 2.5) * r2 * 4.0;
      vec3 c;
      c.r = texture2D(tDiffuse, vUv + d * ab).r;
      c.g = texture2D(tDiffuse, vUv).g;
      c.b = texture2D(tDiffuse, vUv - d * ab).b;
      vec3 g = c;
      float l = dot(g, vec3(0.2126, 0.7152, 0.0722));
      g = mix(vec3(l), g, 1.12);                                   // saturation
      g = g * g * (3.0 - 2.0 * g) * 0.35 + g * 0.65;               // soft S-curve
      vec3 shadowTint = vec3(0.92, 1.0, 1.12), highTint = vec3(1.06, 1.0, 0.92);
      g *= mix(shadowTint, highTint, smoothstep(0.05, 0.6, l));    // split toning
      g += vec3(0.004, 0.006, 0.012) * (1.0 - smoothstep(0.0, 0.08, l)); // lifted, bluish blacks
      gl_FragColor = vec4(mix(c, clamp(g, 0.0, 1.0), amount), 1.0);
    }`,
};

export function createPipeline(renderer, scene, camera) {
  const size = renderer.getDrawingBufferSize(new THREE.Vector2());
  // the composer's buffers don't get the canvas's antialiasing: give them 4x MSAA instead
  const rt = new THREE.WebGLRenderTarget(size.x, size.y, { type: THREE.HalfFloatType, samples: 4 });
  const composer = new EffectComposer(renderer, rt);
  composer.addPass(new RenderPass(scene, camera));
  const ao = new SoftAO(scene, camera, size.x, size.y);
  ao.updateGtaoMaterial({ radius: 2.2, distanceExponent: 1.6, thickness: 2.5, scale: 1.4, samples: 12 });
  ao.updatePdMaterial({ lumaPhi: 10, depthPhi: 2, normalPhi: 3, radius: 6, rings: 2, samples: 12 });
  ao.blendIntensity = 1.0;
  composer.addPass(ao);
  const bloom = new UnrealBloomPass(new THREE.Vector2(size.x / 2, size.y / 2), 0.65, 0.45, 1.1);
  composer.addPass(bloom);
  composer.addPass(new OutputPass());
  const grade = new ShaderPass(GradeShader);
  composer.addPass(grade);
  return { composer, ao, bloom, grade };
}

// A dim, mall-like light probe for reflections: dark walls, rows of ceiling tubes, a glowing
// shopfront band, a moonlit skylight. Only shiny materials get it, so it reads as sheen and
// highlights on floors, glass, chrome and car paint without lighting up the dark.
export function makeEnvironment(renderer) {
  const s = new THREE.Scene();
  const box = new THREE.Mesh(new THREE.BoxGeometry(60, 14, 60), new THREE.MeshBasicMaterial({ color: 0x07080b, side: THREE.BackSide }));
  box.position.y = 5; s.add(box);
  const add = (w, h, d, color, x, y, z) => { const m = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), new THREE.MeshBasicMaterial({ color })); m.position.set(x, y, z); s.add(m); };
  for (let i = -2; i <= 2; i++) for (const z of [-12, 0, 12]) add(0.5, 0.1, 6, new THREE.Color(0.55, 0.6, 0.7), i * 9, 11.8, z);
  for (const [x, z, w, d] of [[0, -29.5, 50, 0.4], [0, 29.5, 50, 0.4], [-29.5, 0, 0.4, 50], [29.5, 0, 0.4, 50]]) {
    add(w, 2.2, d, new THREE.Color(0.32, 0.22, 0.14), x, 2.5, z);   // lit shopfronts
    add(w * 0.6 || 0.3, 0.25, d * 0.6 || 0.3, new THREE.Color(0.9, 0.2, 0.55), x, 5.2, z); // a neon band
  }
  add(16, 0.1, 16, new THREE.Color(0.12, 0.16, 0.3), 0, 11.95, 0); // skylight
  add(60, 0.1, 60, new THREE.Color(0.05, 0.05, 0.05), 0, -1.9, 0);  // floor
  const pm = new THREE.PMREMGenerator(renderer);
  const env = pm.fromScene(s, 0.02).texture;
  pm.dispose();
  return env;
}

// Normal + roughness maps made from a colour texture's own detail (grout, cracks, flecks),
// baked on the GPU (reading canvases back to the CPU is slow).
const _relief = new Map();
let _bake = null;
function reliefMaps(renderer, tex, strength) {
  const key = tex.uuid + strength;
  if (_relief.has(key)) return _relief.get(key);
  const img = tex.image;
  if (!img || !img.width) return null;
  if (!_bake) {
    const mat = new THREE.ShaderMaterial({
      uniforms: { tMap: { value: null }, texel: { value: new THREE.Vector2() }, strength: { value: 1 }, mode: { value: 0 } },
      vertexShader: 'varying vec2 vUv; void main(){ vUv = uv; gl_Position = vec4(position.xy, 0.0, 1.0); }',
      fragmentShader: `uniform sampler2D tMap; uniform vec2 texel; uniform float strength; uniform int mode; varying vec2 vUv;
        float L(vec2 o){ return dot(texture2D(tMap, vUv + o * texel).rgb, vec3(0.299, 0.587, 0.114)); }
        void main(){
          if (mode == 0) {
            float dx = (L(vec2(1,-1)) + 2.0*L(vec2(1,0)) + L(vec2(1,1))) - (L(vec2(-1,-1)) + 2.0*L(vec2(-1,0)) + L(vec2(-1,1)));
            float dy = (L(vec2(-1,1)) + 2.0*L(vec2(0,1)) + L(vec2(1,1))) - (L(vec2(-1,-1)) + 2.0*L(vec2(0,-1)) + L(vec2(1,-1)));
            vec3 n = normalize(vec3(-dx * strength, -dy * strength, 1.0));
            gl_FragColor = vec4(n * 0.5 + 0.5, 1.0);
          } else {
            float m = 0.0; for (int i = -2; i <= 2; i++) for (int j = -2; j <= 2; j++) m += L(vec2(float(i), float(j)) * 6.0);
            m /= 25.0;
            float r = clamp(1.0 + (m - L(vec2(0))) * 2.2, 0.35, 1.0);
            gl_FragColor = vec4(r, r, r, 1.0);
          }
        }`,
      depthTest: false, depthWrite: false,
    });
    const scene = new THREE.Scene(), cam = new THREE.Camera();
    const quad = new THREE.Mesh(new THREE.PlaneGeometry(2, 2), mat); quad.frustumCulled = false; scene.add(quad);
    _bake = { mat, scene, cam };
  }
  const w = img.width, h = img.height;
  const mk = (mode) => {
    const rt = new THREE.WebGLRenderTarget(w, h, { generateMipmaps: true, minFilter: THREE.LinearMipmapLinearFilter, magFilter: THREE.LinearFilter, depthBuffer: false });
    const t = rt.texture; t.wrapS = tex.wrapS; t.wrapT = tex.wrapT; t.repeat.copy(tex.repeat); t.offset.copy(tex.offset);
    _bake.mat.uniforms.tMap.value = tex; _bake.mat.uniforms.texel.value.set(1 / w, 1 / h); _bake.mat.uniforms.strength.value = strength; _bake.mat.uniforms.mode.value = mode;
    const prev = renderer.getRenderTarget();
    renderer.setRenderTarget(rt); renderer.render(_bake.scene, _bake.cam); renderer.setRenderTarget(prev);
    return t;
  };
  const out = { normal: mk(0), rough: mk(1) };
  _relief.set(key, out);
  return out;
}

// Walk the built scene once: anisotropic filtering everywhere, relief on tiled surfaces,
// reflections on shiny ones.
export function enhanceMaterials(scene, renderer, env) {
  const maxAniso = Math.min(16, renderer.capabilities.getMaxAnisotropy());
  const seen = new Set();
  scene.traverse((o) => {
    const mats = Array.isArray(o.material) ? o.material : o.material ? [o.material] : [];
    for (const m of mats) {
      if (seen.has(m)) continue; seen.add(m);
      for (const k of ['map', 'emissiveMap']) if (m[k]) { m[k].anisotropy = maxAniso; m[k].needsUpdate = true; }
      if (!m.isMeshStandardMaterial) continue;
      // relief: repeating canvas textures on surfaces without their own glow
      if (m.map && m.map.wrapS === THREE.RepeatWrapping && !m.emissiveMap && !m.normalMap && !m.transparent) {
        const rough = m.roughness;
        const strength = rough < 0.4 ? 0.7 : 2.2;
        const rm = reliefMaps(renderer, m.map, strength);
        if (rm) {
          m.normalMap = rm.normal; m.normalScale.set(1, 1);
          m.roughnessMap = rm.rough;
          rm.normal.anisotropy = rm.rough.anisotropy = maxAniso;
          m.needsUpdate = true;
        }
      }
      // reflections: shiny or metallic surfaces only
      const shine = Math.max(m.metalness, 1 - m.roughness);
      if (!m.envMap && (m.metalness >= 0.3 || m.roughness <= 0.5)) {
        m.envMap = env;
        m.envMapIntensity = m.transparent ? 1.2 : 0.25 + 0.75 * shine * (m.metalness > 0.5 ? 1 : 0.6);
        m.needsUpdate = true;
      }
    }
  });
}

// The torch's beam: a hot core, a softer halo, a faint ring at the edge and a few smudges
// from the lens, projected through the spotlight.
export function torchCookie() {
  const s = 256, c = document.createElement('canvas'); c.width = c.height = s;
  const g = c.getContext('2d');
  g.fillStyle = '#000'; g.fillRect(0, 0, s, s);
  const gr = g.createRadialGradient(s / 2, s / 2, 0, s / 2, s / 2, s / 2);
  for (const [p, v] of [[0, 255], [0.18, 250], [0.5, 205], [0.8, 175], [0.88, 215], [0.94, 120], [1, 0]]) gr.addColorStop(p, `rgb(${v},${v},${v})`);
  g.fillStyle = gr; g.fillRect(0, 0, s, s);
  g.globalCompositeOperation = 'multiply';
  for (let i = 0; i < 7; i++) { // smudges on the lens
    const a = Math.random() * Math.PI * 2, r = Math.random() * s * 0.33, x = s / 2 + Math.cos(a) * r, y = s / 2 + Math.sin(a) * r, rr = 8 + Math.random() * 22;
    const sg = g.createRadialGradient(x, y, 0, x, y, rr); sg.addColorStop(0, 'rgb(215,215,215)'); sg.addColorStop(1, 'rgb(255,255,255)');
    g.fillStyle = sg; g.fillRect(x - rr, y - rr, rr * 2, rr * 2);
  }
  return new THREE.CanvasTexture(c); // linear: the values are light intensities
}

// The torch's beam made visible: a soft cone of light in the air, and dust drifting through it.
export class TorchBeam {
  constructor(scene, angle = 0.48, length = 16) {
    const R = Math.tan(angle * 0.92) * length;
    const geo = new THREE.CylinderGeometry(0.03, R, length, 32, 8, true);
    geo.translate(0, -length / 2, 0); geo.rotateX(-Math.PI / 2); // apex at the origin, opening toward +z
    this.uni = { uI: { value: 0 }, uLen: { value: length } };
    this.cone = new THREE.Mesh(geo, new THREE.ShaderMaterial({
      uniforms: this.uni, transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, side: THREE.DoubleSide, fog: false,
      vertexShader: `varying float vT; varying vec3 vN; varying vec3 vV;
        uniform float uLen;
        void main(){ vT = position.z / uLen; vec4 mv = modelViewMatrix * vec4(position, 1.0);
          vN = normalize(normalMatrix * normal); vV = normalize(-mv.xyz); gl_Position = projectionMatrix * mv; }`,
      fragmentShader: `varying float vT; varying vec3 vN; varying vec3 vV; uniform float uI;
        void main(){ float edge = pow(abs(dot(normalize(vN), normalize(vV))), 1.6);
          float a = uI * edge * pow(1.0 - clamp(vT, 0.0, 1.0), 1.8) * smoothstep(0.0, 0.08, vT);
          gl_FragColor = vec4(vec3(1.0, 0.94, 0.84) * a, 1.0); }`,
    }));
    this.cone.frustumCulled = false; this.cone.renderOrder = 5; this.cone.userData.noAO = true;
    scene.add(this.cone);
    // dust motes: a box of points that wraps around the camera; only the ones in the beam show
    const N = 700, pos = new Float32Array(N * 3), seed = new Float32Array(N);
    for (let i = 0; i < N; i++) { pos[i * 3] = Math.random() * 10; pos[i * 3 + 1] = Math.random() * 10; pos[i * 3 + 2] = Math.random() * 10; seed[i] = Math.random(); }
    const pg = new THREE.BufferGeometry(); pg.setAttribute('position', new THREE.BufferAttribute(pos, 3)); pg.setAttribute('seed', new THREE.BufferAttribute(seed, 1));
    this.mu = { uCam: { value: new THREE.Vector3() }, uO: { value: new THREE.Vector3() }, uD: { value: new THREE.Vector3(0, 0, -1) }, uI: { value: 0 }, uT: { value: 0 }, uCos: { value: Math.cos(angle * 0.9) }, uScale: { value: 300 } };
    this.motes = new THREE.Points(pg, new THREE.ShaderMaterial({
      uniforms: this.mu, transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, fog: false,
      vertexShader: `attribute float seed; uniform vec3 uCam, uO, uD; uniform float uI, uT, uCos, uScale; varying float vA;
        void main(){
          vec3 drift = vec3(sin(uT * 0.21 + seed * 40.0), sin(uT * 0.13 + seed * 17.0) * 0.6 - uT * 0.03, cos(uT * 0.17 + seed * 23.0)) * 0.6;
          vec3 p = mod(position + drift - uCam + 5.0, 10.0) - 5.0 + uCam;
          vec3 d = p - uO; float dist = length(d); float c = dot(d / max(dist, 1e-3), uD);
          vA = uI * smoothstep(uCos, uCos + 0.04, c) * smoothstep(0.4, 1.2, dist) * (1.0 - smoothstep(4.0, 6.0, dist)) * (0.4 + 0.6 * fract(seed * 7.3));
          vec4 mv = modelViewMatrix * vec4(p, 1.0);
          gl_PointSize = uScale * (0.012 + 0.012 * fract(seed * 3.7)) / -mv.z;
          gl_Position = projectionMatrix * mv; }`,
      fragmentShader: `varying float vA; void main(){ vec2 q = gl_PointCoord - 0.5; float a = vA * smoothstep(0.5, 0.0, length(q)); if (a < 0.003) discard; gl_FragColor = vec4(vec3(1.0, 0.95, 0.85) * a, 1.0); }`,
    }));
    this.motes.frustumCulled = false; this.motes.renderOrder = 6;
    scene.add(this.motes);
  }
  // origin and direction of the torch, its intensity (0..1), the camera position, time
  update(origin, dir, k, cam, t, fogDensity) {
    this.cone.position.copy(origin);
    this.cone.lookAt(origin.x + dir.x, origin.y + dir.y, origin.z + dir.z);
    // denser air (fog) shows the beam more; it's very faint in clear air
    this.uni.uI.value = k * (0.02 + Math.min(0.05, fogDensity * 2.2));
    this.cone.visible = k > 0.01;
    this.mu.uCam.value.copy(cam); this.mu.uO.value.copy(origin); this.mu.uD.value.copy(dir); this.mu.uI.value = k * 0.55; this.mu.uT.value = t;
    this.mu.uScale.value = innerHeight * 0.5;
    this.motes.visible = k > 0.01;
  }
}

// Quality levels. The governor drops a level if the frame rate stays low.
export const QUALITY = [
  { name: 'High', ao: true, pixel: 1.5, bloomRes: 0.5 },
  { name: 'Medium', ao: false, pixel: 1.25, bloomRes: 0.5 },
  { name: 'Low', ao: false, pixel: 1, bloomRes: 0.35 },
];
export class Quality {
  constructor(renderer, pipe, onChange) { this.renderer = renderer; this.pipe = pipe; this.level = 0; this.onChange = onChange; this.acc = 0; this.n = 0; this.lowT = 0; this.auto = true; this.apply(); }
  apply() {
    const q = QUALITY[this.level];
    this.pipe.ao.enabled = q.ao;
    this.renderer.setPixelRatio(Math.min(devicePixelRatio, q.pixel));
    this.resize();
  }
  resize() {
    this.renderer.setSize(innerWidth, innerHeight);
    const pr = this.renderer.getPixelRatio();
    this.pipe.composer.setPixelRatio(pr);
    this.pipe.composer.setSize(innerWidth, innerHeight);
  }
  cycle() { this.auto = false; this.level = (this.level + 1) % QUALITY.length; this.apply(); return QUALITY[this.level].name; }
  // called every frame while playing: if the frame rate sits under ~40 for a few seconds, step down
  tick(dt) {
    if (!this.auto || this.level >= QUALITY.length - 1) return;
    this.acc += dt; this.n++;
    if (this.acc < 1) return;
    const fps = this.n / this.acc; this.acc = 0; this.n = 0;
    this.lowT = fps < 40 ? this.lowT + 1 : Math.max(0, this.lowT - 1);
    if (this.lowT >= 4) { this.lowT = 0; this.level++; this.apply(); this.onChange?.(QUALITY[this.level].name); }
  }
}
