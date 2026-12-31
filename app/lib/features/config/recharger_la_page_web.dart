import 'dart:js_interop';

@JS('window.location.reload')
external void _recharger();

@JS('document.baseURI')
external String get _base;

void rechargerLaPage() => _recharger();

/// Celle du `<base href>`, et non `Uri.base` : depuis « /chatmelier/scan/consulter », `version.json` se cherchait dans
/// « /chatmelier/scan/ » et n'y était pas.
Uri adresseDuSite() => Uri.parse(_base);
