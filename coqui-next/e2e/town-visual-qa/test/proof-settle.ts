// Pure test for "the camera has stopped moving": the last `need` readings agree in zoom step, corner, fov
// and (within `eps`) camera position and target, and no camera fade is running.
/** 1 mm: at the 10 m the overview camera sits from the room that is a tenth of a pixel on a phone. The camera's own easing keeps creeping below it for a long time, so a tighter bound never settles. */
export const SUB_PIXEL = 1e-3;

export interface CameraReading {
  readonly zoomStep: number;
  readonly corner: string;
  readonly fade: number;
  readonly position: readonly number[];
  readonly target: readonly number[];
  readonly rendered: readonly number[] | null;
  readonly fov: number | null;
}

const close = (a: readonly number[] | null, b: readonly number[] | null, eps: number) =>
  a === null || b === null ? a === b : a.length === b.length && a.every((value, index) => Math.abs(value - (b[index] ?? Number.NaN)) <= eps);

export function sameView(a: CameraReading, b: CameraReading, eps = SUB_PIXEL): boolean {
  return a.zoomStep === b.zoomStep && a.corner === b.corner && (a.fov === b.fov || (a.fov !== null && b.fov !== null && Math.abs(a.fov - b.fov) <= eps)) &&
    close(a.position, b.position, eps) && close(a.target, b.target, eps) && close(a.rendered, b.rendered, eps);
}

export function cameraSettled(readings: readonly CameraReading[], need = 6, eps = SUB_PIXEL): boolean {
  if (readings.length < need) return false;
  const tail = readings.slice(-need);
  const first = tail[0];
  return first !== undefined && tail.every((reading) => reading.fade === 1 && sameView(first, reading, eps));
}
