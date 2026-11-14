// One camera, three modes: first person, over-the-shoulder third person, and a tactical top-down view.
import * as THREE from 'three';
import { pointBlocked } from './physics.js';

export const MODES = ['first', 'third', 'top'];

export class CameraRig {
  constructor(camera, world) {
    this.camera = camera; this.world = world;
    this.mode = 'first'; this.shake = 0; this.snap = true;
    this._eye = new THREE.Vector3(); this._dir = new THREE.Vector3(); this._tmp = new THREE.Vector3();
    this.topPos = new THREE.Vector3();
    this.thirdDist = 3.0;
  }
  setMode(m) {
    this.mode = m;
    this.camera.fov = m === 'top' ? 55 : 60;
    this.camera.updateProjectionMatrix();
    this.snap = true;
  }
  cycle() { this.setMode(MODES[(MODES.indexOf(this.mode) + 1) % MODES.length]); return this.mode; }
  addShake(v) { this.shake = Math.max(this.shake, v); }

  updateVisibility(playerFloor) {
    this.world.floors.forEach((B, f) => {
      if (this.mode === 'top') {
        B.group.visible = f <= playerFloor;
        B.ceilGroup.visible = f < playerFloor;
      } else {
        B.group.visible = true; B.ceilGroup.visible = true;
      }
    });
  }

  update(player, dt) {
    const cam = this.camera, eye = player.eye(this._eye), dir = player.lookDir(this._dir);
    player.body.visible = this.mode !== 'first';
    player.syncBody();
    this.updateVisibility(player.floor);
    const sh = this.shake; this.shake = Math.max(0, this.shake - dt * 1.6);
    const jx = (Math.random() - 0.5) * sh * 0.06, jy = (Math.random() - 0.5) * sh * 0.06;

    if (this.mode === 'first') {
      cam.position.copy(eye);
      cam.rotation.set(player.pitch + jy, player.yaw + jx, Math.sin(player.bobPhase) * 0.004 * player.speed, 'YXZ');
    } else if (this.mode === 'third') {
      const rx = Math.cos(player.yaw), rz = -Math.sin(player.yaw);
      const px = eye.x + rx * 0.45, py = eye.y + 0.25, pz = eye.z + rz * 0.45;
      const cols = this.world.floors[player.floor].colliders;
      const floorY = player.floor * 6;
      let d = this.thirdDist;
      for (let s = 0.3; s <= this.thirdDist; s += 0.1) {
        const x = px - dir.x * s, y = py - dir.y * s, z = pz - dir.z * s;
        if (y < floorY + 0.2 || y > floorY + 5.6 || pointBlocked(x, z, y - floorY, cols, 0.2)) { d = Math.max(0.2, s - 0.25); break; }
      }
      cam.position.set(px - dir.x * d, py - dir.y * d, pz - dir.z * d);
      cam.lookAt(px + dir.x * 6, py + dir.y * 6, pz + dir.z * 6);
      cam.rotation.x += jy; cam.rotation.y += jx;
    } else {
      const fx = -Math.sin(player.yaw), fz = -Math.cos(player.yaw);
      const want = this._tmp.set(player.pos.x - fx * 6, player.pos.y + 24, player.pos.z - fz * 6);
      if (this.snap) this.topPos.copy(want); else this.topPos.lerp(want, Math.min(1, dt * 5));
      cam.position.copy(this.topPos);
      cam.up.set(0, 1, 0);
      cam.lookAt(player.pos.x + fx * 3, player.pos.y, player.pos.z + fz * 3);
    }
    this.snap = false;
  }
}
