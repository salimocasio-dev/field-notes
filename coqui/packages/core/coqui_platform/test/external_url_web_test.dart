@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:coqui_platform/coqui_platform.dart';
import 'package:flutter_test/flutter_test.dart';

// The interop part, in Chrome: `flutter test --platform chrome`. window.open is replaced by a stub that
// records its calls, and the public createExternalUrlOpener() is driven.

JSAny? _eval(String code) =>
    globalContext.callMethod<JSAny?>('eval'.toJS, code.toJS);

// mode: 'ok', 'null', 'closed', 'throws', 'replaceThrows'
void _install(String mode) {
  _eval('''
(function () {
  const st = { opens: [], replaces: [], closes: 0, win: null };
  window.__ext = st;
  window.__extOpen = window.open;
  window.open = function (a, b) {
    st.opens.push([a, b]);
    if ('$mode' === 'throws') throw new Error('no');
    if ('$mode' === 'null') return null;
    const w = {
      opener: window,
      closed: '$mode' === 'closed',
      location: { replace(u) {
        if ('$mode' === 'replaceThrows') throw new Error('no');
        st.replaces.push(u);
      } },
      close() { st.closes++; },
    };
    st.win = w;
    return w;
  };
})()
''');
}

void _restore() {
  _eval('''
(function () {
  if (window.__extOpen) window.open = window.__extOpen;
  delete window.__extOpen;
  delete window.__ext;
})()
''');
}

int _int(String code) => (_eval(code) as JSNumber).toDartInt;
String _str(String code) => (_eval(code) as JSString).toDart;

const _url = 'https://www.youtube.com/watch?v=x';

void main() {
  tearDown(_restore);

  test('opens a blank tab, cuts the opener and sends it to the link', () async {
    _install('ok');
    final r = createExternalUrlOpener()(Uri.parse(_url));
    expect(await r, true);
    expect(_int('window.__ext.opens.length'), 1);
    expect(_str('window.__ext.opens[0][0]'), '');
    expect(_str('window.__ext.opens[0][1]'), '_blank');
    expect(_eval('window.__ext.win.opener'), isNull);
    expect(_int('window.__ext.replaces.length'), 1);
    expect(_str('window.__ext.replaces[0]'), _url);
  });

  test('a blocked pop-up (null) gives false', () async {
    _install('null');
    expect(await createExternalUrlOpener()(Uri.parse(_url)), false);
    expect(_int('window.__ext.replaces.length'), 0);
  });

  test('a closed window gives false', () async {
    _install('closed');
    expect(await createExternalUrlOpener()(Uri.parse(_url)), false);
    expect(_int('window.__ext.replaces.length'), 0);
  });

  test('window.open throwing gives false', () async {
    _install('throws');
    expect(await createExternalUrlOpener()(Uri.parse(_url)), false);
  });

  test('location.replace throwing gives false and closes the tab', () async {
    _install('replaceThrows');
    expect(await createExternalUrlOpener()(Uri.parse(_url)), false);
    expect(_int('window.__ext.closes'), 1);
  });

  test('a javascript: link gives false and opens nothing', () async {
    _install('ok');
    expect(
      await createExternalUrlOpener()(Uri.parse('javascript:alert(1)')),
      false,
    );
    expect(_int('window.__ext.opens.length'), 0);
  });
}
