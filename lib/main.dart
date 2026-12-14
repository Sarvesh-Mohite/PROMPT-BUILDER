import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const PromptBuilderApp());

class PromptBuilderApp extends StatelessWidget {
  const PromptBuilderApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Prompt Builder', debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: const Color(0xffd85b9c), useMaterial3: true),
        darkTheme: ThemeData(colorSchemeSeed: const Color(0xffd85b9c), useMaterial3: true, brightness: Brightness.dark),
        themeMode: ThemeMode.system, home: const BuilderHome());
}

class BuilderHome extends StatefulWidget {
  const BuilderHome({super.key});
  @override
  State<BuilderHome> createState() => _BuilderHomeState();
}

class _BuilderHomeState extends State<BuilderHome> {
  List<Map<String, dynamic>> sections = [];
  List<Map<String, dynamic>> options = [];
  Map<String, dynamic> baseBody = {};
  final Map<String, Map<String, dynamic>> picks = {};
  int step = 0;
  bool loading = true, preview = true, userMode = true;
  String? lastPrompt, editingSavedId;
  static const _dataKey = 'starter_data_v2';

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_dataKey) ?? prefs.getString('starter_data');
    final decoded = raw == null ? jsonDecode(await rootBundle.loadString('assets/starter_data.json')) : jsonDecode(raw);
    sections = List<Map<String, dynamic>>.from(decoded['sections'] ?? []);
    options = List<Map<String, dynamic>>.from(decoded['options'] ?? []);
    baseBody = Map<String, dynamic>.from(decoded['baseBody'] is Map ? decoded['baseBody'] : {});
    if (raw == null) await _persistData();
    if (mounted) setState(() => loading = false);
  }

  Future<void> _persistData() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_dataKey, jsonEncode({'version': 2, 'sections': sections, 'options': options, 'baseBody': baseBody}));
  }

  String val(String key, {String fallback = ''}) => (picks[key]?['promptText'] ?? picks[key]?['label'] ?? fallback).toString();
  List<Map<String, dynamic>> get visibleSections {
    final mix = val('cat') == 'mix';
    return sections.where((s) {
      final k = s['key'];
      if (userMode && ['ln', 'fr', 'ar'].contains(k)) return false;
      if (['top', 'topc', 'bot', 'botc'].contains(k)) return mix;
      if (['out', 'oc'].contains(k)) return !mix;
      return true;
    }).toList();
  }
  List<Map<String, dynamic>> optionsFor(String key) {
    var result = options.where((o) => o['sectionKey'] == key).toList();
    if (key == 'out' && picks['cat'] != null) result = result.where((o) => o['group'] == picks['cat']!['promptText']).toList();
    return result;
  }
  String linkedKey(String key) => const {'hs':'hc','out':'oc','top':'topc','bot':'botc'}[key] ?? '';
  Map<String, dynamic> imageMeta(Map<String, dynamic> o) => Map<String, dynamic>.from(o['images'] is Map ? o['images'] : {});
  String? imagePath(Map<String, dynamic> o, {bool back = false}) {
    final m = imageMeta(o); final k = linkedKey((o['sectionKey'] ?? '').toString());
    final color = k.isEmpty ? '' : val(k);
    final variants = Map<String, dynamic>.from(m[back ? 'backVariants' : 'variants'] is Map ? m[back ? 'backVariants' : 'variants'] : {});
    final path = (color.isNotEmpty ? variants[color] : null) ?? m[back ? 'backDefault' : 'default'];
    return path is String && path.isNotEmpty ? path : null;
  }
  bool lockedFit(Map<String, dynamic> o) => o['fit'] is Map && o['fit']['locked'] == true;
  bool available(Map<String, dynamic> o) {
    final key = (o['sectionKey'] ?? '').toString();
    const colorToStyle = {'hc':'hs','oc':'out','topc':'top','botc':'bot'};
    if (colorToStyle.containsKey(key)) {
      final style = picks[colorToStyle[key]];
      if (style != null) {
        final variants = imageMeta(style)['variants'];
        if (variants is Map && variants.isNotEmpty && !variants.containsKey((o['promptText'] ?? o['label']).toString())) return false;
      }
    }
    final colorKey = linkedKey(key);
    if (colorKey.isNotEmpty && imageMeta(o)['variants'] is Map && (imageMeta(o)['variants'] as Map).isNotEmpty) {
      final color = val(colorKey); if (color.isNotEmpty && !(imageMeta(o)['variants'] as Map).containsKey(color)) return false;
    }
    return true;
  }

  void choose(Map<String, dynamic> o) {
    final key = o['sectionKey'].toString();
    setState(() { if (picks[key]?['id'] == o['id']) { picks.remove(key); } else { picks[key] = Map<String, dynamic>.from(o); }
      // Clear dependent choices only when they no longer have a matching image variant.
      final dep = linkedKey(key);
      if (dep.isNotEmpty && picks[dep] != null && !available(picks[dep]!)) picks.remove(dep);
    });
  }

  String assemble() {
    final count = int.tryParse(val('n', fallback: '1')) ?? 1;
    final b = StringBuffer();
    if (count > 1) b.writeln('Generate $count separate images, one image each, of the same adult woman. Keep her identity, face, hair, body proportions, outfit, background, lighting and styling consistent; vary only the specified pose, expression and camera angle.\n');
    final type = val('ph', fallback: 'fashion editorial photograph');
    b.write('Photorealistic $type of an adult ');
    final intro = [val('age'), val('eth')].where((x) => x.isNotEmpty).join(' ');
    b.write('$intro woman');
    final traits = ['body','skin','face','eyes'].map(val).where((x) => x.isNotEmpty).join(', ');
    if (traits.isNotEmpty) b.write(' with $traits');
    final hair = [val('hc'), val('hs')].where((x) => x.isNotEmpty).join(' ');
    if (hair.isNotEmpty) b.write('. Hair: $hair');
    if (val('mk').isNotEmpty) b.write('. Makeup: ${val('mk')}');
    if (count == 1 && val('exp').isNotEmpty) b.write('. Expression: ${val('exp')}');
    b.write('.\n\n');
    String garment(String style, String color) {
      if (style.isEmpty) return color.isEmpty ? '' : '$color garment';
      if (color.isEmpty) return style;
      return '$color ${style.replaceFirst(RegExp(r'^(a|an)\s+'), '')}';
    }
    final outfitParts = <String>[];
    if (val('cat') == 'mix') {
      final top = garment(val('top'), val('topc')), bottom = garment(val('bot'), val('botc'));
      if (top.isNotEmpty) outfitParts.add(top);
      if (bottom.isNotEmpty) outfitParts.add('paired with $bottom');
    } else { final outfit = garment(val('out'), val('oc')); if (outfit.isNotEmpty) outfitParts.add(outfit); }
    if (val('fab').isNotEmpty) outfitParts.add('in ${val('fab')}');
    if (val('acc').isNotEmpty) outfitParts.add('styled with ${val('acc')}');
    if (outfitParts.isNotEmpty) b.write('Outfit: ${outfitParts.join(', ')}.');
    if (val('shoe').isNotEmpty) b.write(' Footwear: ${val('shoe')}.');
    if (outfitParts.isNotEmpty || val('shoe').isNotEmpty) b.write('\n\n');
    if (count == 1) {
      if (val('pose').isNotEmpty) b.write('Pose: ${val('pose')}. ');
      if (val('ang').isNotEmpty) b.write('Camera angle: ${val('ang')}.');
      if (val('pose').isNotEmpty || val('ang').isNotEmpty) b.write('\n\n');
    } else {
      b.writeln('Variations:');
      for (var i = 1; i <= count; i++) {
        final p = i == 1 ? val('pose') : val('p$i');
        final e = i == 1 ? val('exp') : val('x$i');
        final a = i == 1 ? val('ang') : val('a$i');
        b.writeln('Image $i: ${[if (p.isNotEmpty) 'pose: $p', if (e.isNotEmpty) 'expression: $e', if (a.isNotEmpty) 'camera angle: $a'].join('; ')}.');
      }
      b.write('\n');
    }
    if (val('bg').isNotEmpty) b.write('Background: ${val('bg')}.\n\n');
    final lighting = val('lt'); if (lighting.isNotEmpty) b.write('Lighting: $lighting. ');
    b.write('No text, no watermark, no logos. Shot on ${val('ln', fallback: 'an 85mm lens at f/4')}, ${val('fr')}${val('fr').isNotEmpty ? ', ' : ''}${val('ar')}${val('ar').isNotEmpty ? ' aspect ratio, ' : ''}photorealistic, high detail, natural skin texture, ${val('sty', fallback: 'tasteful editorial fashion style')}.');
    return b.toString();
  }

  Widget _layer(Map<String, dynamic> o, double w, double h, {bool back = false}) {
    final path = imagePath(o, back: back); if (path == null || !lockedFit(o) || !File(path).existsSync()) return const SizedBox.shrink();
    final f = Map<String, dynamic>.from(o['fit']);
    final cx = (f['centerX'] as num?)?.toDouble() ?? .5, cy = (f['centerY'] as num?)?.toDouble() ?? .5;
    final scale = (f['scale'] as num?)?.toDouble() ?? .6, angle = ((f['rotationDeg'] as num?)?.toDouble() ?? 0) * pi / 180;
    final width = w * scale;
    return Positioned(left: w * cx - width / 2, top: h * cy - width / 2, width: width,
      child: Transform.rotate(angle: angle, child: Transform.flip(flipX: f['flipX'] == true, child: Image.file(File(path), fit: BoxFit.contain))));
  }
  Widget _previewWidget() {
    const w = 112.0, h = 156.0;
    final layers = <Widget>[];
    final bg = picks['bg'];
    if (bg != null) {
      final p = imagePath(bg);
      if (p != null && File(p).existsSync()) {
        layers.add(Positioned.fill(child: Image.file(File(p), fit: BoxFit.cover)));
      }
    }
    if (picks['hs'] != null) layers.add(_layer(picks['hs']!, w, h, back: true));
    final skin = picks['skin'];
    final variants = Map<String, dynamic>.from(baseBody['variants'] is Map ? baseBody['variants'] : {});
    final skinName = skin == null ? '' : (skin['promptText'] ?? skin['label']).toString();
    final bodyPath = (variants[skinName] ?? baseBody['default'])?.toString();
    if (bodyPath != null && File(bodyPath).existsSync()) {
      layers.add(Positioned.fill(child: Image.file(File(bodyPath), fit: BoxFit.contain)));
    } else if (skin != null) {
      layers.add(_layer(skin, w, h, back: true));
    }
    for (final k in ['hs', 'out', 'top', 'bot', 'acc', 'shoe']) {
      if (picks[k] != null) layers.add(_layer(picks[k]!, w, h));
    }
    final hasBody = bodyPath != null && File(bodyPath).existsSync();
    return Container(
      height: 190,
      margin: const EdgeInsets.all(10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(children: [
        SizedBox(
          width: 126,
          child: Center(
            child: Container(
              width: w,
              height: h,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    ...layers,
                    if (!hasBody) const Center(child: Icon(Icons.person_outline, size: 76, color: Colors.grey)),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Live preview', style: TextStyle(fontWeight: FontWeight.bold)),
              Text('Skin: ${val('skin', fallback: '—')}', maxLines: 1, overflow: TextOverflow.ellipsis),
              Text('Hair: ${val('hs', fallback: '—')}', maxLines: 1, overflow: TextOverflow.ellipsis),
              Text('Outfit: ${val('out', fallback: val('top', fallback: '—'))}', maxLines: 1, overflow: TextOverflow.ellipsis),
              Text('Background: ${val('bg', fallback: '—')}', maxLines: 1, overflow: TextOverflow.ellipsis),
              const Text('Faceless layout preview', style: TextStyle(fontSize: 10)),
            ],
          ),
        ),
        TextButton(onPressed: () => setState(() => preview = false), child: const Text('Hide')),
      ]),
    );
  }

  Future<void> _finish() async {
    lastPrompt = assemble();
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ResultScreen(text: lastPrompt!, onSave: _saveCurrent, onEdit: _editCurrent)));
  }
  Future<void> _saveCurrent() async {
    final selected = Map<String, dynamic>.fromEntries(picks.entries.map((e) => MapEntry(e.key, Map<String, dynamic>.from(e.value))));
    if (editingSavedId == null) { await _saveSnapshot(assemble(), selected); return; }
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList('saved_prompts') ?? [];
    final index = list.indexWhere((raw) { try { return jsonDecode(raw)['id'] == editingSavedId; } catch (_) { return false; } });
    if (index >= 0) {
      final item = Map<String, dynamic>.from(jsonDecode(list[index]));
      item['picks'] = selected; item['text'] = assemble(); item['date'] = DateTime.now().toIso8601String();
      list[index] = jsonEncode(item); await prefs.setStringList('saved_prompts', list);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved prompt updated.')));
    } else { await _saveSnapshot(assemble(), selected); }
  }
  Future<void> _saveSnapshot(String text, Map<String, dynamic> selected, {String? name}) async {
    final p = await SharedPreferences.getInstance(); final list = p.getStringList('saved_prompts') ?? [];
    list.add(jsonEncode({'id': DateTime.now().microsecondsSinceEpoch.toString(), 'name': name ?? 'Prompt ${list.length + 1}', 'date': DateTime.now().toIso8601String(), 'picks': selected, 'text': text}));
    await p.setStringList('saved_prompts', list);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved on this device.')));
  }
  Future<void> _editCurrent() async { if (!mounted) return; Navigator.pop(context); setState(() => step = 0); }
  Future<void> _openSaved() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => SavedScreen(onOpen: (item) async {
      editingSavedId = item['id']?.toString();
      picks.clear();
      final raw = item['picks'];
      if (raw is Map) raw.forEach((k, v) { if (v is Map) picks[k.toString()] = Map<String, dynamic>.from(v); });
      setState(() => step = 0);
      await Navigator.push(context, MaterialPageRoute(builder: (_) => ResultScreen(
        text: item['text']?.toString() ?? '',
        onSave: _saveCurrent,
        onEdit: () { Navigator.popUntil(context, (route) => route.isFirst); setState(() {}); },
      )));
    })));
  }

  Future<void> _developerLogin() async {
    final p = await SharedPreferences.getInstance();
    final until = p.getInt('dev_lock_until') ?? 0;
    if (DateTime.now().millisecondsSinceEpoch < until) { _snack('Developer access is temporarily locked.'); return; }
    final ctrl = TextEditingController();
    final pass = await showDialog<String>(context: context, builder: (c) => AlertDialog(title: const Text('Developer access'), content: TextField(controller: ctrl, obscureText: true, decoration: const InputDecoration(labelText: 'Password')), actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('Unlock'))]));
    if (pass == null) return;
    final salt = p.getString('dev_salt'); final hash = p.getString('dev_hash');
    final valid = hash == null ? pass == '1234' : _hashPassword(pass, salt ?? '') == hash;
    if (!valid) { final attempts = (p.getInt('dev_attempts') ?? 0) + 1; await p.setInt('dev_attempts', attempts); if (attempts >= 5) { await p.setInt('dev_lock_until', DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch); await p.setInt('dev_attempts', 0); } _snack('Incorrect password.'); return; }
    await p.setInt('dev_attempts', 0);
    if (mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => DeveloperScreen(sections: sections, options: options, onChanged: _persistData, onImport: _importData, onExport: _exportData, onPassword: _changePassword, onFit: _editFit)));
  }
  String _hashPassword(String password, String salt) { var bytes = utf8.encode('$salt:$password'); for (var i = 0; i < 12000; i++) { bytes = sha256.convert(bytes).bytes; } return sha256.convert(bytes).toString(); }
  Future<void> _changePassword() async {
    final a = TextEditingController(), b = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: const Text('Change developer password'), content: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller: a, obscureText: true, decoration: const InputDecoration(labelText: 'New password')), TextField(controller: b, obscureText: true, decoration: const InputDecoration(labelText: 'Confirm password'))]), actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save'))]));
    if (ok != true) return; if (a.text.length < 8 || a.text != b.text) { _snack('Use matching passwords with at least 8 characters.'); return; }
    final p = await SharedPreferences.getInstance(); final salt = List.generate(16, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    await p.setString('dev_salt', salt); await p.setString('dev_hash', _hashPassword(a.text, salt)); _snack('Developer password updated.');
  }
  Future<void> _editFit(Map<String, dynamic> option) async {
    final fit = Map<String, dynamic>.from(option['fit'] is Map ? option['fit'] : {'centerX': .5, 'centerY': .5, 'scale': .6, 'rotationDeg': 0, 'flipX': false});
    await Navigator.push(context, MaterialPageRoute(builder: (_) => FitEditor(option: option, fit: fit, onSave: (v) async { option['fit'] = v; await _persistData(); })));
    if (mounted) setState(() {});
  }
  Future<void> _exportData() async {
    final data = <String, dynamic>{'version': 2, 'sections': sections, 'options': options, 'baseBody': baseBody};
    final paths = <String>{};
    void collect(dynamic value) {
      if (value is String && (value.startsWith('/') || value.startsWith('\\'))) paths.add(value);
      if (value is Map) value.values.forEach(collect);
      if (value is List) value.forEach(collect);
    }
    collect(data);
    final archive = Archive();
    var index = 0;
    final archiveNames = <String, String>{};
    for (final path in paths) {
      final file = File(path);
      if (await file.exists()) {
        final name = 'images/${index++}_${file.uri.pathSegments.isEmpty ? 'asset' : file.uri.pathSegments.last}';
        archiveNames[path] = name;
        final bytes = await file.readAsBytes();
        archive.addFile(ArchiveFile(name, bytes.length, bytes));
      }
    }
    void rewrite(dynamic node) {
      if (node is Map) {
        for (final key in node.keys.toList()) {
          final value = node[key];
          if (value is String && archiveNames.containsKey(value)) node[key] = archiveNames[value];
          else rewrite(value);
        }
      }
      if (node is List) { for (var i = 0; i < node.length; i++) { final value = node[i]; if (value is String && archiveNames.containsKey(value)) node[i] = archiveNames[value]; else rewrite(value); } }
    }
    rewrite(data);
    final json = utf8.encode(jsonEncode(data));
    archive.addFile(ArchiveFile('prompt_builder_data.json', json.length, json));
    final bytes = ZipEncoder().encode(archive);
    if (bytes == null) { _snack('Could not create export.'); return; }
    final path = await FilePicker.platform.saveFile(dialogTitle: 'Export Prompt Builder backup', fileName: 'prompt_builder_backup.zip', type: FileType.custom, allowedExtensions: ['zip']);
    if (path == null) return;
    await File(path).writeAsBytes(bytes, flush: true);
    _snack('Backup exported.');
  }
  Future<void> _importData() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['json', 'zip'], withData: true);
    if (result == null || result.files.single.bytes == null) return;
    try {
      final f = result.files.single; Map<String, dynamic> data;
      if (f.extension?.toLowerCase() == 'zip') {
        final zip = ZipDecoder().decodeBytes(f.bytes!);
        final entry = zip.files.firstWhere((x) => x.name.endsWith('.json'));
        data = jsonDecode(utf8.decode(entry.content as List<int>));
        final dir = await getApplicationDocumentsDirectory();
        for (final item in zip.files.where((x) => x.isFile && x.name.startsWith('images/'))) {
          final safeName = item.name.split('/').last.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
          final target = File('${dir.path}/$safeName');
          await target.writeAsBytes(item.content as List<int>, flush: true);
          void replace(dynamic node) {
            if (node is Map) {
              for (final key in node.keys.toList()) {
                final value = node[key];
                if (value == item.name) node[key] = target.path;
                else replace(value);
              }
            }
            if (node is List) {
              for (var i = 0; i < node.length; i++) {
                if (node[i] == item.name) node[i] = target.path;
                else replace(node[i]);
              }
            }
          }
          replace(data);
        }
      } else { data = jsonDecode(utf8.decode(f.bytes!)); }
      final newSections = List<Map<String, dynamic>>.from(data['sections']); final newOptions = List<Map<String, dynamic>>.from(data['options']);
      if (newSections.isEmpty || newOptions.isEmpty) throw const FormatException('Missing sections or options');
      sections = newSections; options = newOptions; baseBody = Map<String, dynamic>.from(data['baseBody'] is Map ? data['baseBody'] : {}); await _persistData();
      if (mounted) setState(() {}); _snack('Data imported successfully.');
    } catch (e) { _snack('Import failed: invalid backup (${e.runtimeType}).'); }
  }
  void _snack(String s) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s))); }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final visible = visibleSections; if (visible.isEmpty) return const Scaffold(body: Center(child: Text('No wizard sections configured.'))); if (step >= visible.length) step = visible.length - 1;
    final section = visible[step]; final key = section['key'].toString(); final list = optionsFor(key);
    return Scaffold(appBar: AppBar(title: Text('Step ${step + 1} of ${visible.length}'), actions: [
      IconButton(tooltip: 'My prompts', icon: const Icon(Icons.bookmarks_outlined), onPressed: _openSaved),
      PopupMenuButton<String>(onSelected: (v) { if (v == 'dev') _developerLogin(); if (v == 'mode') setState(() => userMode = !userMode); if (v == 'reset') setState(() { picks.clear(); editingSavedId = null; step = 0; }); }, itemBuilder: (_) => [const PopupMenuItem(value: 'mode', child: Text('Toggle user / advanced mode')), const PopupMenuItem(value: 'dev', child: Text('Developer tools')), const PopupMenuItem(value: 'reset', child: Text('Start a new prompt'))]),
    ]), body: Column(children: [LinearProgressIndicator(value: (step + 1) / visible.length), if (preview) _previewWidget() else Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => setState(() => preview = true), child: const Text('Show preview'))),
      Container(width: double.infinity, padding: const EdgeInsets.all(18), color: Theme.of(context).colorScheme.secondaryContainer, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${section['emoji'] ?? '✦'}  ${section['title']}', style: Theme.of(context).textTheme.headlineSmall), Text(section['subtitle']?.toString() ?? '')])),
      Expanded(child: GridView.builder(padding: const EdgeInsets.all(14), gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, childAspectRatio: 2.8, crossAxisSpacing: 9, mainAxisSpacing: 9), itemCount: list.length, itemBuilder: (c, i) { final o = list[i]; final selected = picks[key]?['id'] == o['id']; final enabled = available(o); return FilterChip(label: Text(o['label'].toString(), maxLines: 2, overflow: TextOverflow.ellipsis), selected: selected, onSelected: enabled ? (_) => choose(o) : null, showCheckmark: false); })),
      if (list.any((o) => !available(o))) const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: Text('Some image variants are unavailable for this style and colour.', style: TextStyle(fontSize: 12))),
      SafeArea(child: Padding(padding: const EdgeInsets.all(12), child: Row(children: [TextButton(onPressed: () => setState(() => picks.remove(key)), child: const Text('Skip')), const Spacer(), if (step > 0) OutlinedButton(onPressed: () => setState(() => step--), child: const Text('Back')), const SizedBox(width: 8), OutlinedButton(onPressed: _finish, child: const Text('Finish')), const SizedBox(width: 8), FilledButton(onPressed: () => setState(() => step = step + 1 > visible.length - 1 ? visible.length - 1 : step + 1), child: const Text('Next'))]))),
    ]));
  }
}

class ResultScreen extends StatelessWidget {
  final String text; final Future<void> Function() onSave; final VoidCallback onEdit;
  const ResultScreen({super.key, required this.text, required this.onSave, required this.onEdit});
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Your prompt')), body: Padding(padding: const EdgeInsets.all(16), child: Column(children: [Expanded(child: SingleChildScrollView(child: SelectableText(text, style: Theme.of(context).textTheme.bodyLarge))), Wrap(spacing: 8, runSpacing: 8, children: [FilledButton.icon(onPressed: () async { await Clipboard.setData(ClipboardData(text: text)); if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Prompt copied.'))); }, icon: const Icon(Icons.copy), label: const Text('Copy')), OutlinedButton.icon(onPressed: onSave, icon: const Icon(Icons.save), label: const Text('Save')), OutlinedButton.icon(onPressed: onEdit, icon: const Icon(Icons.edit), label: const Text('Edit choices'))])])));
}

class SavedScreen extends StatefulWidget {
  final Future<void> Function(Map<String, dynamic>) onOpen;
  const SavedScreen({super.key, required this.onOpen});
  @override State<SavedScreen> createState() => _SavedScreenState();
}
class _SavedScreenState extends State<SavedScreen> {
  List<Map<String, dynamic>> items = [];
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async { final p = await SharedPreferences.getInstance(); final raw = p.getStringList('saved_prompts') ?? []; if (!mounted) return; setState(() => items = raw.map((x) => Map<String, dynamic>.from(jsonDecode(x))).toList()); }
  Future<void> _persist() async { final p = await SharedPreferences.getInstance(); await p.setStringList('saved_prompts', items.map(jsonEncode).toList()); }
  Future<void> _rename(int i) async { final c = TextEditingController(text: items[i]['name']); final ok = await showDialog<bool>(context: context, builder: (d) => AlertDialog(title: const Text('Rename prompt'), content: TextField(controller: c, autofocus: true), actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save'))])); if (ok == true && c.text.trim().isNotEmpty) { setState(() => items[i]['name'] = c.text.trim()); await _persist(); } }
  Future<void> _delete(int i) async { final ok = await showDialog<bool>(context: context, builder: (d) => AlertDialog(title: const Text('Delete saved prompt?'), content: Text('Delete “${items[i]['name']}”?'), actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete'))])); if (ok == true) { setState(() => items.removeAt(i)); await _persist(); } }
  Future<void> _duplicate(int i) async { final copy = Map<String, dynamic>.from(items[i]); copy['id'] = DateTime.now().microsecondsSinceEpoch.toString(); copy['name'] = '${copy['name']} copy'; copy['date'] = DateTime.now().toIso8601String(); setState(() => items.insert(0, copy)); await _persist(); }
  @override Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('My prompts')), body: items.isEmpty ? const Center(child: Text('No saved prompts yet.')) : ListView.builder(itemCount: items.length, itemBuilder: (c, i) => Card(child: ListTile(title: Text(items[i]['name']?.toString() ?? 'Untitled'), subtitle: Text(items[i]['text']?.toString() ?? '', maxLines: 2, overflow: TextOverflow.ellipsis), onTap: () => widget.onOpen(items[i]), trailing: PopupMenuButton<String>(onSelected: (v) { if (v == 'rename') _rename(i); if (v == 'duplicate') _duplicate(i); if (v == 'delete') _delete(i); }, itemBuilder: (_) => [const PopupMenuItem(value: 'rename', child: Text('Rename')), const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')), const PopupMenuItem(value: 'delete', child: Text('Delete'))])))));
}

class DeveloperScreen extends StatefulWidget {
  final List<Map<String, dynamic>> sections, options; final Future<void> Function() onChanged, onImport, onExport, onPassword; final Future<void> Function(Map<String, dynamic>) onFit;
  const DeveloperScreen({super.key, required this.sections, required this.options, required this.onChanged, required this.onImport, required this.onExport, required this.onPassword, required this.onFit});
  @override State<DeveloperScreen> createState() => _DeveloperScreenState();
}
class _DeveloperScreenState extends State<DeveloperScreen> {
  String? selectedSection;
  List<Map<String, dynamic>> get shown => widget.options.where((o) => selectedSection == null || o['sectionKey'] == selectedSection).toList();
  Future<void> _editOption([Map<String, dynamic>? option]) async {
    final label = TextEditingController(text: option?['label']?.toString() ?? ''), prompt = TextEditingController(text: option?['promptText']?.toString() ?? ''), group = TextEditingController(text: option?['group']?.toString() ?? '');
    final key = selectedSection ?? widget.sections.first['key'].toString();
    final ok = await showDialog<bool>(context: context, builder: (d) => AlertDialog(title: Text(option == null ? 'Add option' : 'Edit option'), content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller: label, decoration: const InputDecoration(labelText: 'Display label')), TextField(controller: prompt, decoration: const InputDecoration(labelText: 'Prompt text')), TextField(controller: group, decoration: const InputDecoration(labelText: 'Group (optional)'))])), actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save'))]));
    if (ok != true || label.text.trim().isEmpty) return;
    if (option == null) widget.options.add({'sectionKey': key, 'id': 'custom_${DateTime.now().microsecondsSinceEpoch}', 'label': label.text.trim(), 'promptText': prompt.text.trim().isEmpty ? label.text.trim() : prompt.text.trim(), if (group.text.trim().isNotEmpty) 'group': group.text.trim()});
    else { option['label'] = label.text.trim(); option['promptText'] = prompt.text.trim().isEmpty ? label.text.trim() : prompt.text.trim(); if (group.text.trim().isNotEmpty) option['group'] = group.text.trim(); else option.remove('group'); }
    await widget.onChanged(); if (mounted) setState(() {});
  }
  Future<void> _attachImage(Map<String, dynamic> o) async {
    final variant = TextEditingController();
    final useVariant = await showDialog<bool>(context: context, builder: (d) => AlertDialog(
      title: const Text('Image variant'),
      content: TextField(controller: variant, decoration: const InputDecoration(labelText: 'Colour key (blank = default)', hintText: 'Must match the colour option text')),
      actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Choose image'))],
    ));
    if (useVariant != true) return;
    final picked = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
    if (picked == null) return;
    final file = picked.files.single;
    final dir = await getApplicationDocumentsDirectory();
    final ext = (file.extension ?? 'png').toLowerCase();
    final name = 'option_${o['id']}_${DateTime.now().millisecondsSinceEpoch}.$ext';
    final target = File('${dir.path}/$name');
    if (file.path != null) { await File(file.path!).copy(target.path); }
    else if (file.bytes != null) { await target.writeAsBytes(file.bytes!, flush: true); }
    final images = Map<String, dynamic>.from(o['images'] is Map ? o['images'] : {});
    if (variant.text.trim().isEmpty) { images['default'] = target.path; }
    else {
      final variants = Map<String, dynamic>.from(images['variants'] is Map ? images['variants'] : {});
      variants[variant.text.trim()] = target.path;
      images['variants'] = variants;
    }
    o['images'] = images;
    o['fit'] = {'centerX': .5, 'centerY': .5, 'scale': .6, 'rotationDeg': 0, 'flipX': false, 'locked': false};
    await widget.onChanged(); if (mounted) setState(() {});
  }
  Future<void> _bulkImportImages() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.image, allowMultiple: true, withData: true);
    if (picked == null) return;
    final dir = await getApplicationDocumentsDirectory();
    var attached = 0;
    for (final file in picked.files) {
      final stem = (file.name).replaceFirst(RegExp(r'\.[^.]+$'), '');
      final parts = stem.split('__');
      if (parts.isEmpty) continue;
      final matches = widget.options.where((o) => o['id'].toString() == parts.first);
      if (matches.isEmpty) continue;
      final option = matches.first;
      final target = File('${dir.path}/bulk_${DateTime.now().microsecondsSinceEpoch}_${file.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}');
      if (file.path != null) { await File(file.path!).copy(target.path); }
      else if (file.bytes != null) { await target.writeAsBytes(file.bytes!, flush: true); }
      else { continue; }
      final images = Map<String, dynamic>.from(option['images'] is Map ? option['images'] : {});
      if (parts.length == 1 || parts[1].toLowerCase() == 'default') { images['default'] = target.path; }
      else {
        final variants = Map<String, dynamic>.from(images['variants'] is Map ? images['variants'] : {});
        variants[parts.sublist(1).join('__')] = target.path;
        images['variants'] = variants;
      }
      option['images'] = images;
      option['fit'] = Map<String, dynamic>.from(option['fit'] is Map ? option['fit'] : {'centerX': .5, 'centerY': .5, 'scale': .6, 'rotationDeg': 0, 'flipX': false, 'locked': false});
      attached++;
    }
    await widget.onChanged();
    if (mounted) { setState(() {}); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Attached images to $attached option(s). Filename format: optionId__colour.ext'))); }
  }
  Future<void> _delete(Map<String, dynamic> o) async { final ok = await showDialog<bool>(context: context, builder: (d) => AlertDialog(title: const Text('Remove option?'), content: Text(o['label'].toString()), actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Remove'))])); if (ok == true) { widget.options.remove(o); await widget.onChanged(); setState(() {}); } }
  @override Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Developer tools'), actions: [PopupMenuButton<String>(onSelected: (v) { if (v == 'import') widget.onImport(); if (v == 'export') widget.onExport(); if (v == 'password') widget.onPassword(); if (v == 'bulk') _bulkImportImages(); }, itemBuilder: (_) => [const PopupMenuItem(value: 'import', child: Text('Import JSON / ZIP')), const PopupMenuItem(value: 'export', child: Text('Export backup ZIP')), const PopupMenuItem(value: 'bulk', child: Text('Bulk import images')), const PopupMenuItem(value: 'password', child: Text('Change password'))])]), body: Column(children: [Padding(padding: const EdgeInsets.all(12), child: DropdownButtonFormField<String?>(value: selectedSection, decoration: const InputDecoration(labelText: 'Filter section'), items: [const DropdownMenuItem(value: null, child: Text('All sections')), ...widget.sections.map((s) => DropdownMenuItem(value: s['key'].toString(), child: Text(s['title'].toString())))], onChanged: (v) => setState(() => selectedSection = v))), Card(child: ListTile(leading: const Icon(Icons.analytics_outlined), title: const Text('Image coverage'), subtitle: Text('${widget.options.where((o) => o['images'] is Map && (o['images'] as Map).isNotEmpty).length} of ${widget.options.length} options have image metadata'), onTap: () => showDialog(context: context, builder: (d) => AlertDialog(title: const Text('Image coverage by section'), content: SizedBox(width: double.maxFinite, child: ListView(shrinkWrap: true, children: widget.sections.map((s) { final group = widget.options.where((o) => o['sectionKey'] == s['key']).toList(); final count = group.where((o) => o['images'] is Map && (o['images'] as Map).isNotEmpty).length; return ListTile(title: Text(s['title'].toString()), subtitle: Text('$count / ${group.length} options with images')); }).toList())), actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Close'))])))), Expanded(child: ListView.builder(itemCount: shown.length, itemBuilder: (c, i) { final o = shown[i]; final fit = o['fit'] is Map; return ListTile(title: Text(o['label'].toString()), subtitle: Text('${o['sectionKey']} · ${o['promptText']}'), trailing: PopupMenuButton<String>(onSelected: (v) { if (v == 'edit') _editOption(o); if (v == 'delete') _delete(o); if (v == 'fit') widget.onFit(o); if (v == 'image') _attachImage(o); }, itemBuilder: (_) => [const PopupMenuItem(value: 'edit', child: Text('Edit')), const PopupMenuItem(value: 'image', child: Text('Attach image')), const PopupMenuItem(value: 'fit', child: Text('Adjust preview fit')), const PopupMenuItem(value: 'delete', child: Text('Delete'))]), leading: Icon(fit ? Icons.image : Icons.text_fields)); })), SafeArea(child: Padding(padding: const EdgeInsets.all(12), child: FilledButton.icon(onPressed: () => _editOption(), icon: const Icon(Icons.add), label: const Text('Add option'))))]));
}

class FitEditor extends StatefulWidget {
  final Map<String, dynamic> option, fit; final Future<void> Function(Map<String, dynamic>) onSave;
  const FitEditor({super.key, required this.option, required this.fit, required this.onSave});
  @override State<FitEditor> createState() => _FitEditorState();
}
class _FitEditorState extends State<FitEditor> {
  late Map<String, dynamic> fit;
  @override void initState() { super.initState(); fit = Map<String, dynamic>.from(widget.fit); }
  double v(String k, double d) => (fit[k] as num?)?.toDouble() ?? d;
  Widget slider(String label, String key, double min, double max) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('$label: ${v(key, .5).toStringAsFixed(2)}'), Slider(value: v(key, .5).clamp(min, max).toDouble(), min: min, max: max, onChanged: (x) => setState(() => fit[key] = x))]);
  @override Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: Text('Fit: ${widget.option['label']}'), actions: [TextButton(onPressed: () async { fit['locked'] = true; await widget.onSave(fit); if (mounted) Navigator.pop(context); }, child: const Text('Save'))]), body: ListView(padding: const EdgeInsets.all(18), children: [const Text('Set the normalized overlay position and scale. Image assets must be supplied by the developer.'), slider('Horizontal center', 'centerX', 0, 1), slider('Vertical center', 'centerY', 0, 1), slider('Scale', 'scale', .05, 1.5), slider('Rotation (degrees)', 'rotationDeg', -180, 180), SwitchListTile(title: const Text('Flip horizontally'), value: fit['flipX'] == true, onChanged: (x) => setState(() => fit['flipX'] = x)), SwitchListTile(title: const Text('Lock fit for preview'), value: fit['locked'] == true, onChanged: (x) => setState(() => fit['locked'] = x))]));
}
