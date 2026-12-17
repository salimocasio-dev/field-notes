export class UpstreamError extends Error {
  constructor() {
    super('upstream unavailable');
    this.name = 'UpstreamError';
  }
}
