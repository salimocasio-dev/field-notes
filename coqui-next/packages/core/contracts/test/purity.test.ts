// The package is pure: only relative imports inside src (plus `zod` in src/quest/ alone), and no
// host, clock, randomness or renderer in the source. Comments and interface member names are not scanned.
import { readdirSync, readFileSync } from 'node:fs';
import { posix } from 'node:path';
import ts from 'typescript';
import { describe, expect, test } from 'vitest';

const SRC = new URL('../src/', import.meta.url);

const files = readdirSync(SRC, { recursive: true, encoding: 'utf8' })
  .filter((path) => path.endsWith('.ts'))
  .sort();

const BANNED_NAMES: ReadonlySet<string> = new Set([
  'window',
  'document',
  'localStorage',
  'sessionStorage',
  'indexedDB',
  'navigator',
  'fetch',
  'XMLHttpRequest',
  'three',
  'react',
]);

interface Findings {
  readonly specifiers: string[];
  readonly banned: string[];
}

function scan(path: string): Findings {
  return scanText(path, readFileSync(new URL(path, SRC), 'utf8'));
}

// An interface member may share a host name (WebPageFetcher.fetch); using the host one may not.
function isMemberName(node: ts.Identifier): boolean {
  const parent = node.parent;
  return (ts.isMethodSignature(parent) || ts.isPropertySignature(parent)) && parent.name === node;
}

function scanText(path: string, text: string): Findings {
  const source = ts.createSourceFile(path, text, ts.ScriptTarget.Latest, true);
  const specifiers: string[] = [];
  const banned: string[] = [];
  const visit = (node: ts.Node): void => {
    if (
      (ts.isImportDeclaration(node) || ts.isExportDeclaration(node)) &&
      node.moduleSpecifier !== undefined &&
      ts.isStringLiteral(node.moduleSpecifier)
    ) {
      specifiers.push(node.moduleSpecifier.text);
    }
    if (ts.isImportTypeNode(node)) specifiers.push(node.argument.getText(source));
    if (ts.isCallExpression(node) && node.expression.kind === ts.SyntaxKind.ImportKeyword) {
      specifiers.push(node.arguments[0]?.getText(source) ?? '');
    }
    if (ts.isIdentifier(node) && BANNED_NAMES.has(node.text) && !isMemberName(node)) {
      banned.push(node.text);
    }
    if (ts.isPropertyAccessExpression(node)) {
      const text = node.getText(source);
      if (text === 'Date.now' || text === 'Math.random') banned.push(text);
    }
    if (ts.isNewExpression(node) && node.expression.getText(source) === 'Date') {
      banned.push('new Date(');
    }
    ts.forEachChild(node, visit);
  };
  visit(source);
  return { specifiers, banned };
}

// The one bare specifier: Quest Factory files under quest/ import zod. Everything else stays
// relative and inside src.
function isAllowedSpecifier(path: string, specifier: string): boolean {
  if (specifier === 'zod') return path.startsWith('quest/');
  return /^\.\.?\//.test(specifier) && !posix.join(posix.dirname(path), specifier).startsWith('..');
}

test('package.json declares no dependencies', () => {
  const manifest = JSON.parse(
    readFileSync(new URL('../package.json', import.meta.url), 'utf8'),
  ) as Record<string, unknown>;
  for (const key of [
    'dependencies',
    'devDependencies',
    'peerDependencies',
    'optionalDependencies',
  ]) {
    expect(manifest).not.toHaveProperty(key);
  }
  expect(manifest['exports']).toEqual({ '.': './src/index.ts' });
});

describe('every source file', () => {
  test('there are sources to scan', () => {
    expect(files).toContain('index.ts');
    expect(files.length).toBeGreaterThan(40);
  });

  test.each(files)('%s is pure', (path) => {
    const { specifiers, banned } = scan(path);
    expect(banned).toEqual([]);
    for (const specifier of specifiers) {
      expect(isAllowedSpecifier(path, specifier), `${path} imports "${specifier}"`).toBe(true);
    }
  });
});

test('an interface member may be named fetch, but fetch may not be used', () => {
  const { banned } = scanText(
    'sample.ts',
    'interface F { fetch(url: string): void; readonly window: number }\n' +
      'export const a = fetch;\nexport const b = globalThis.fetch;\n',
  );
  expect(banned).toEqual(['fetch', 'fetch']);
});

test('zod is allowed in quest/ files only, and no other bare specifier is', () => {
  expect(isAllowedSpecifier('quest/ids.ts', 'zod')).toBe(true);
  expect(isAllowedSpecifier('quest/ids.ts', './world-manifest')).toBe(true);
  expect(isAllowedSpecifier('check.ts', 'zod')).toBe(false);
  expect(isAllowedSpecifier('town/state.ts', 'zod')).toBe(false);
  expect(isAllowedSpecifier('quest/ids.ts', 'zod/v4')).toBe(false);
  expect(isAllowedSpecifier('quest/ids.ts', 'react')).toBe(false);
  expect(isAllowedSpecifier('quest/ids.ts', '../../outside')).toBe(false);
  expect(isAllowedSpecifier('check.ts', './json')).toBe(true);
});

test('a non-quest file that imports zod is found by the scan', () => {
  const { specifiers } = scanText('check.ts', "import { z } from 'zod';\nexport const a = z;\n");
  expect(specifiers).toEqual(['zod']);
  expect(specifiers.every((specifier) => isAllowedSpecifier('check.ts', specifier))).toBe(false);
});
