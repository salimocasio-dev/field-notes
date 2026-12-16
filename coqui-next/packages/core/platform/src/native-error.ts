// What a rejected plugin call carries (Capacitor's `code` and `data`).

function property(value: unknown, name: string): unknown {
  return typeof value === 'object' && value !== null ? Reflect.get(value, name) : undefined;
}

export function errorCode(error: unknown): string | null {
  const code = property(error, 'code');
  return typeof code === 'string' ? code : null;
}

export function errorData(error: unknown, name: string): unknown {
  return property(property(error, 'data'), name);
}

export function errorMessage(error: unknown): string {
  const message = property(error, 'message');
  return typeof message === 'string' ? message : String(error);
}
