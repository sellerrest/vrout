import 'package:material_ui/material_ui.dart';

import 'geobases.dart';
import 'glass_select.dart';
import 'theme_settings.dart';
import 'vrout_dialog.dart';

class GeobaseSettings extends StatefulWidget {
  const GeobaseSettings({
    super.key,
    required this.repository,
    required this.onUpdate,
  });

  final GeoRepository repository;
  final VoidCallback onUpdate;

  @override
  State<GeobaseSettings> createState() => _GeobaseSettingsState();
}

class _GeobaseSettingsState extends State<GeobaseSettings> {
  late Future<List<GeoSource>> sources = widget.repository.sources();
  bool busy = false;
  String? status;

  Future<void> run(Future<String> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      status = 'Загрузка и проверка геобазы…';
    });
    try {
      final result = await action();
      widget.onUpdate();
      if (mounted) {
        setState(() {
          status = result;
          sources = widget.repository.sources();
        });
      }
    } on Exception catch (error) {
      if (mounted) {
        setState(
          () => status = error is FormatException
              ? error.message
              : 'Не удалось загрузить геобазу. Проверьте ссылку и подключение.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> add() async {
    final result =
        await showVroutDialog<({String name, GeoKind kind, Uri url})>(
          context: context,
          builder: (_) => const _AddGeobase(),
        );
    if (!mounted || result == null) return;
    await run(() async {
      await widget.repository.add(result.name, result.kind, result.url);
      return 'Добавлена геобаза «${result.name}».';
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: sources,
    builder: (context, snapshot) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          children: [
            for (final source in snapshot.data ?? GeoSource.defaults)
              SettingsRow(
                title: source.name,
                value: source.url,
                icon: Icons.public_rounded,
                trailing: IconButton(
                  tooltip: 'Загрузить или обновить ${source.name}',
                  onPressed: busy
                      ? null
                      : () => run(() async {
                          final index = await widget.repository.refresh(source);
                          return '«${source.name}»: загружено категорий — ${index.length}.';
                        }),
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ),
            SettingsRow(
              title: 'Добавить геобазу по ссылке',
              icon: Icons.add_rounded,
              onTap: busy ? null : add,
            ),
          ],
        ),
        if (status != null)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(status!),
          ),
        if (busy)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: LinearProgressIndicator(),
          ),
      ],
    ),
  );
}

class _AddGeobase extends StatefulWidget {
  const _AddGeobase();
  @override
  State<_AddGeobase> createState() => _AddGeobaseState();
}

class _AddGeobaseState extends State<_AddGeobase> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final url = TextEditingController();
  GeoKind kind = GeoKind.geosite;

  @override
  void dispose() {
    name.dispose();
    url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => VroutDialog(
    title: const Text('Добавить геобазу'),
    icon: Icons.public_rounded,
    content: Form(
      key: form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: name,
            decoration: const InputDecoration(labelText: 'Название'),
            maxLength: 80,
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Укажите название.'
                : null,
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: url,
            decoration: const InputDecoration(
              labelText: 'Прямая ссылка на .dat',
            ),
            keyboardType: TextInputType.url,
            validator: (value) => GeoSource.parseUrl(value ?? '') == null
                ? 'Укажите ссылку HTTP или HTTPS.'
                : null,
          ),
          const SizedBox(height: 12),
          GlassSelect<GeoKind>(
            initialValue: kind,
            decoration: const InputDecoration(labelText: 'Тип геобазы'),
            items: [
              for (final item in GeoKind.values)
                DropdownMenuItem(value: item, child: Text(item.title)),
            ],
            onChanged: (value) => kind = value ?? kind,
          ),
        ],
      ),
    ),
    actions: [
      FilledButton(
        onPressed: () {
          if (!form.currentState!.validate()) return;
          Navigator.pop(context, (
            name: name.text.trim(),
            kind: kind,
            url: GeoSource.parseUrl(url.text)!,
          ));
        },
        child: const Text('Загрузить'),
      ),
    ],
  );
}
