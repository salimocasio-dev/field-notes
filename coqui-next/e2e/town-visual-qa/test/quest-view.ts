import * as THREE from 'three';
import type { QuestSession } from '@coqui/testing';
import type { TownSceneDescriptor } from '@coqui/town-scenes';
import type { NavMesh } from 'navcat';
import { requireValue } from './fixture.ts';
import type { RenderObserver } from './observe.ts';
import { data, projected } from './quest-audits.ts';
import type { VisualQuest } from './quest-fixture.ts';
import './quest-view.css';

export function questOverlay() {
  const root = document.createElement('aside');
  root.className = 'town-quest-overlay';
  document.body.append(root);
  const clear = () => { root.replaceChildren(); };
  function hud(prompt: string) {
    clear();
    const heading = document.createElement('p');
    heading.className = 'town-quest-hud';
    heading.textContent = prompt;
    root.append(heading);
  }
  function dialogue(line: Extract<ReturnType<QuestSession['view']>['objectives'][number], { kind: 'dialogue' }>['line'],
    glossary: VisualQuest['glossary']) {
    const node = document.createElement('section');
    node.className = 'town-quest-dialogue';
    node.setAttribute('aria-label', 'Diálogo');
    const paragraph = document.createElement('p');
    paragraph.textContent = line.text;
    node.append(paragraph);
    const meaning = document.createElement('output');
    for (const id of line.vocabIds) {
      const word = requireValue(glossary[id], `glossary ${id}`);
      const chip = document.createElement('button');
      chip.type = 'button';
      chip.textContent = word.word;
      chip.addEventListener('click', () => { meaning.textContent = word.meaning; });
      node.append(chip);
    }
    node.append(meaning);
    root.querySelector('.town-quest-dialogue')?.remove();
    root.append(node);
  }

  function overhead(scene: TownSceneDescriptor, mesh: NavMesh, render: RenderObserver) {
    const { minX, maxX, minZ, maxZ } = scene.walkBounds;
    const aspect = innerWidth / innerHeight;
    const halfW = Math.max(maxX - minX, (maxZ - minZ) * aspect) * 0.58;
    const halfH = halfW / aspect;
    const midX = (minX + maxX) / 2;
    const midZ = (minZ + maxZ) / 2;
    const camera = new THREE.OrthographicCamera(-halfW, halfW, halfH, -halfH, 0.05, 200);
    camera.position.set(midX, 20, midZ);
    camera.up.set(0, 0, -1);
    camera.lookAt(midX, 0, midZ);
    camera.updateMatrixWorld();
    render.cameraOverride = camera;

    clear();
    const canvas = document.createElement('canvas');
    canvas.width = innerWidth;
    canvas.height = innerHeight;
    const ctx = requireValue(canvas.getContext('2d'), 'debug canvas');
    function polygon(points: readonly THREE.Vector3[], stroke: string, fill?: string) {
      ctx.beginPath();
      for (const [index, point] of points.entries()) {
        const { x, y } = projected(point, camera);
        if (index === 0) ctx.moveTo(x, y);
        else ctx.lineTo(x, y);
      }
      ctx.closePath();
      if (fill) {
        ctx.fillStyle = fill;
        ctx.fill();
      }
      ctx.strokeStyle = stroke;
      ctx.stroke();
    }
    let polygons = 0;
    for (const tile of Object.values(mesh.tiles)) {
      for (const poly of tile.polys) {
        polygon(poly.vertices.map((index) => new THREE.Vector3().fromArray(tile.vertices, index * 3)),
          '#76edcf', '#4dc4a850');
        polygons += 1;
      }
    }
    let hitboxes = 0;
    render.scene?.traverseVisible((object) => {
      if (!(object instanceof THREE.Mesh) || data(object)['isHitProxy'] !== true || data(object)['hitDisabled'] === true) return;
      const { min, max } = new THREE.Box3().setFromObject(object);
      polygon([
        new THREE.Vector3(min.x, max.y, min.z), new THREE.Vector3(max.x, max.y, min.z),
        new THREE.Vector3(max.x, max.y, max.z), new THREE.Vector3(min.x, max.y, max.z),
      ], '#ffc46f');
      hitboxes += 1;
    });
    const legend = document.createElement('p');
    legend.className = 'town-quest-legend';
    legend.textContent = 'Malla de navegación (verde) · zonas de toque (ámbar)';
    root.append(canvas, legend);
    return { polygons, hitboxes };
  }
  return { clear, hud, dialogue, overhead };
}
