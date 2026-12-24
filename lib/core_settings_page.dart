import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'app_preferences.dart';
import 'core_options.dart';
import 'routing.dart';
import 'theme_settings.dart';
import 'vrout_dialog.dart';

enum CoreSettingsSection { connection, ping, dns }

class CoreTools extends StatefulWidget {
  const CoreTools({
    super.key,
    required this.routing,
    required this.onSave,
    required this.section,
    required this.onOpenDns,
  });

  final Routing routing;
  final CoreSettingsSection section;
  final VoidCallback onOpenDns;
  final ValueChanged<Routing> onSave;

  @override
  State<CoreTools> createState() => _CoreToolsState();
}

class _CoreToolsState extends State<CoreTools> {
  late final interfaces = NetworkInterface.list(type: InternetAddressType.any);

  @override
  Widget build(BuildContext context) {
    final routing = widget.routing;
    final options = routing.options;
    final dns = routing.dns;
    void saveOptions(CoreOptions value) =>
        widget.onSave(widget.routing.copyWith(options: value));

    if (widget.section == CoreSettingsSection.ping) {
      return SettingsGroup(
        heading: uiText(context, 'Пинг', 'Ping'),
        children: [
          _input(
            'Тайм-аут пинга',
            'Ping timeout',
            '${options.timeout}',
            (value) => saveOptions(options.copyWith(timeout: int.parse(value))),
            summary: '${options.timeout} ${uiText(context, 'мс', 'ms')}',
            number: true,
            validate: (value) {
              final timeout = int.tryParse(value);
              return timeout != null && timeout >= 1 && timeout <= 60000
                  ? null
                  : uiText(
                      context,
                      'Допустимо от 1 до 60000 мс.',
                      'Enter 1 to 60000 ms.',
                    );
            },
          ),
          _input(
            'URL для теста',
            'Test URL',
            options.testUrl,
            (value) => saveOptions(options.copyWith(testUrl: value)),
            validate: (value) => CoreOptions.parseTestUrl(value) == null
                ? uiText(
                    context,
                    'Укажите URL HTTP или HTTPS.',
                    'Enter an HTTP or HTTPS URL.',
                  )
                : null,
          ),
          _choice('Тип пинга', 'Ping type', options.pingMethod, {
            for (final method in PingMethod.values)
              method: method == PingMethod.icmp
                  ? uiText(context, 'ICMP · напрямую', 'ICMP · direct')
                  : method.name.toUpperCase(),
          }, (value) => saveOptions(options.copyWith(pingMethod: value))),
          if ([PingMethod.get, PingMethod.head].contains(options.pingMethod))
            _toggle(
              'Keepalive',
              'Keepalive',
              options.keepAlive,
              (value) => saveOptions(options.copyWith(keepAlive: value)),
            ),
        ],
      );
    }
    if (widget.section == CoreSettingsSection.dns) return _dnsSettings(dns);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          heading: uiText(context, 'Соединение', 'Connection'),
          children: [
            _input(
              'Путь к mihomo.exe',
              'Path to mihomo.exe',
              routing.corePath,
              (value) =>
                  widget.onSave(widget.routing.copyWith(corePath: value)),
              hint: r'C:\VPN\mihomo.exe',
            ),
            FutureBuilder(
              future: interfaces,
              builder: (context, snapshot) => _choice(
                'Сетевой интерфейс',
                'Network interface',
                routing.networkInterface,
                {
                  '': uiText(context, 'Автоматически', 'Automatic'),
                  if (routing.networkInterface.isNotEmpty)
                    routing.networkInterface: routing.networkInterface,
                  for (final item in snapshot.data ?? <NetworkInterface>[])
                    item.name: item.name,
                },
                (value) => widget.onSave(
                  widget.routing.copyWith(networkInterface: value),
                ),
              ),
            ),
            _input(
              'Порт системного прокси',
              'System proxy port',
              '${routing.port}',
              (value) => widget.onSave(
                widget.routing.copyWith(port: int.parse(value)),
              ),
              number: true,
              validate: (value) {
                final port = int.tryParse(value);
                if (port == null || port < 1 || port > 65535) {
                  return uiText(
                    context,
                    'Укажите порт от 1 до 65535.',
                    'Enter a port from 1 to 65535.',
                  );
                }
                if (routing.inbounds.any((item) => item.port == port) ||
                    int.tryParse(dns.listen.split(':').last) == port) {
                  return uiText(
                    context,
                    'Этот порт уже используется.',
                    'This port is already in use.',
                  );
                }
                return null;
              },
            ),
            _toggle(
              'IPv6',
              'IPv6',
              options.ipv6,
              (value) => saveOptions(options.copyWith(ipv6: value)),
            ),
          ],
        ),
        const SizedBox(height: 27),
        SettingsGroup(
          heading: 'TUN',
          children: [
            _choice('Режим стека', 'Stack mode', options.tunStack, {
              for (final stack in TunStack.values) stack: stack.name,
            }, (value) => saveOptions(options.copyWith(tunStack: value))),
            _toggle(
              'Обходить локальные адреса',
              'Bypass local addresses',
              options.bypassLocal,
              (value) => saveOptions(options.copyWith(bypassLocal: value)),
            ),
          ],
        ),
        const SizedBox(height: 27),
        SettingsGroup(
          heading: uiText(context, 'Опции', 'Options'),
          children: [
            SettingsRow(
              icon: Icons.dns_outlined,
              title: uiText(context, 'Перехват DNS', 'DNS interception'),
              value: _dnsModeLabel(dns.mode),
              trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              onTap: widget.onOpenDns,
            ),
          ],
        ),
      ],
    );
  }

  String _dnsModeLabel(DnsMode mode) => switch (mode) {
    DnsMode.proxy => uiText(
      context,
      'Резолвить через прокси',
      'Resolve through proxy',
    ),
    DnsMode.fakeIp => 'Fake IP',
  };

  Widget _dnsSettings(DnsSettings dns) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SettingsGroup(
        heading: uiText(context, 'Режим DNS', 'DNS mode'),
        children: [
          for (final mode in DnsMode.values)
            SettingsRow(
              title: _dnsModeLabel(mode),
              selected: mode == dns.mode,
              trailing: mode == dns.mode
                  ? const Icon(Icons.check_rounded, size: 20)
                  : null,
              onTap: mode == dns.mode
                  ? null
                  : () => _saveDns((dns) => dns.copyWith(mode: mode)),
            ),
        ],
      ),
      const SizedBox(height: 10),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Text(
          dns.mode == DnsMode.proxy
              ? uiText(
                  context,
                  'При включённом TUN выбранный VPN-выход передаёт DNS через VPN и возвращает реальные IP. Прямой выход отправляет DNS напрямую и тоже возвращает реальные IP.',
                  'With TUN enabled, a VPN exit resolves DNS through the VPN and returns real IPs. The direct exit resolves DNS directly and also returns real IPs.',
                )
              : uiText(
                  context,
                  'При включённом TUN выбранный VPN-выход передаёт DNS через VPN и возвращает Fake IP. Прямой выход отправляет DNS напрямую и возвращает реальные IP.',
                  'With TUN enabled, a VPN exit resolves DNS through the VPN and returns Fake IP addresses. The direct exit resolves DNS directly and returns real IPs.',
                ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
      const SizedBox(height: 24),
      SettingsGroup(
        heading: uiText(context, 'Опции', 'Options'),
        children: [
          _input(
            'Прослушивание',
            'Listen',
            dns.listen,
            (value) => _saveDns((dns) => dns.copyWith(listen: value)),
            hint: '127.0.0.1:1053',
            validate: _validateDnsListen,
          ),
          _toggle(
            'IPv6',
            'IPv6',
            dns.ipv6,
            (value) => _saveDns((dns) => dns.copyWith(ipv6: value)),
          ),
          _toggle(
            'Prefer H3',
            'Prefer H3',
            dns.preferH3,
            (value) => _saveDns((dns) => dns.copyWith(preferH3: value)),
          ),
        ],
      ),
      if (dns.mode == DnsMode.fakeIp) ...[
        const SizedBox(height: 24),
        SettingsGroup(
          heading: 'Fake-IP',
          children: [
            _input(
              'Фильтр Fake-IP',
              'Fake-IP filter',
              dns.fakeIpFilter.join('\n'),
              (value) =>
                  _saveDns((dns) => dns.copyWith(fakeIpFilter: _lines(value))),
              multiline: true,
            ),
            _choice(
              'Режим фильтра Fake-IP',
              'Fake-IP filter mode',
              dns.fakeIpFilterMode,
              {for (final mode in FakeIpFilterMode.values) mode: mode.name},
              (value) =>
                  _saveDns((dns) => dns.copyWith(fakeIpFilterMode: value)),
            ),
          ],
        ),
      ],
      const SizedBox(height: 24),
      SettingsGroup(
        heading: 'Nameserver',
        children: [
          _resolvers(
            'Default Nameserver',
            dns.bootstrap,
            (value) => _saveDns((dns) => dns.copyWith(bootstrap: value)),
            requiredList: true,
            bootstrap: true,
          ),
          _resolvers(
            'Nameserver',
            dns.primary,
            (value) => _saveDns((dns) => dns.copyWith(primary: value)),
            requiredList: true,
            routed: true,
          ),
          _resolvers(
            'Fallback',
            dns.fallback,
            (value) => _saveDns((dns) => dns.copyWith(fallback: value)),
            routed: true,
          ),
          _resolvers(
            'Proxy Server Nameserver',
            dns.proxyServers,
            (value) => _saveDns((dns) => dns.copyWith(proxyServers: value)),
          ),
          _resolvers(
            'Direct Nameserver',
            dns.directServers,
            (value) => _saveDns((dns) => dns.copyWith(directServers: value)),
          ),
        ],
      ),
    ],
  );

  void _saveDns(DnsSettings Function(DnsSettings) change) {
    final routing = widget.routing;
    widget.onSave(routing.copyWith(dns: change(routing.dns)));
  }

  String? _validateDnsListen(String value) {
    if (value.isEmpty) return null;
    final endpoint = Uri.tryParse('udp://$value');
    final port = endpoint?.port ?? 0;
    final address = endpoint?.host ?? '';
    if (endpoint == null ||
        endpoint.userInfo.isNotEmpty ||
        endpoint.hasQuery ||
        endpoint.hasFragment ||
        endpoint.path.isNotEmpty ||
        (address.isNotEmpty && InternetAddress.tryParse(address) == null) ||
        port < 1 ||
        port > 65535) {
      return uiText(
        context,
        'Укажите IP и порт, например 127.0.0.1:1053.',
        'Enter an IP and port, for example 127.0.0.1:1053.',
      );
    }
    if (widget.routing.port == port ||
        widget.routing.inbounds.any((item) => item.port == port)) {
      return uiText(
        context,
        'Этот порт уже используется.',
        'This port is already in use.',
      );
    }
    return null;
  }

  List<String> _lines(String value) => value
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();

  Widget _resolvers(
    String title,
    List<String> values,
    ValueChanged<List<String>> change, {
    bool requiredList = false,
    bool routed = false,
    bool bootstrap = false,
  }) => _input(
    title,
    title,
    values.join('\n'),
    (value) => change(_lines(value)),
    multiline: true,
    validate: (value) {
      final entries = _lines(value);
      if (requiredList && entries.isEmpty) {
        return uiText(
          context,
          'Укажите хотя бы один DNS-сервер.',
          'Enter at least one DNS server.',
        );
      }
      for (final entry in entries) {
        final endpoint = DnsSettings.endpoint(entry);
        final valid =
            endpoint != null &&
            (!bootstrap ||
                InternetAddress.tryParse(Uri.parse(endpoint).host) != null);
        if (!valid && !(!routed && !bootstrap && entry == 'system')) {
          return uiText(
            context,
            'Проверьте адрес DNS: $entry',
            'Check the DNS address: $entry',
          );
        }
      }
      return null;
    },
  );

  Widget _toggle(String ru, String en, bool value, ValueChanged<bool> change) =>
      SettingsRow(
        title: uiText(context, ru, en),
        onTap: () => change(!value),
        trailing: Switch(value: value, onChanged: change),
      );

  Widget _choice<T>(
    String ru,
    String en,
    T current,
    Map<T, String> labels,
    ValueChanged<T> change,
  ) => SettingsRow(
    title: uiText(context, ru, en),
    value: labels[current],
    trailing: const Icon(Icons.unfold_more_rounded, size: 19),
    onTap: () async {
      final picked = await showVroutDialog<T>(
        context: context,
        builder: (context) => VroutDialog(
          title: Text(uiText(context, ru, en)),
          icon: Icons.tune_rounded,
          width: 440,
          content: SettingsGroup(
            background: Colors.transparent,
            children: [
              for (final entry in labels.entries)
                SettingsRow(
                  title: entry.value,
                  selected: entry.key == current,
                  trailing: entry.key == current
                      ? const Icon(Icons.check_rounded)
                      : null,
                  onTap: () => Navigator.pop(context, entry.key),
                ),
            ],
          ),
        ),
      );
      if (mounted && picked != null && picked != current) change(picked);
    },
  );

  Widget _input(
    String ru,
    String en,
    String value,
    ValueChanged<String> change, {
    String? summary,
    String? hint,
    bool multiline = false,
    bool number = false,
    String? Function(String)? validate,
  }) => SettingsRow(
    title: uiText(context, ru, en),
    value: summary ?? (value.isEmpty ? '—' : value.split('\n').join(' · ')),
    trailing: const Icon(Icons.chevron_right_rounded, size: 20),
    onTap: () async {
      final picked = await showVroutDialog<String>(
        context: context,
        builder: (context) => _SettingInput(
          title: uiText(context, ru, en),
          initial: value,
          hint: hint,
          multiline: multiline,
          number: number,
          validate: validate,
        ),
      );
      if (mounted && picked != null && picked != value) change(picked);
    },
  );
}

class _SettingInput extends StatefulWidget {
  const _SettingInput({
    required this.title,
    required this.initial,
    this.hint,
    required this.multiline,
    required this.number,
    this.validate,
  });

  final String title, initial;
  final String? hint;
  final bool multiline, number;
  final String? Function(String)? validate;

  @override
  State<_SettingInput> createState() => _SettingInputState();
}

class _SettingInputState extends State<_SettingInput> {
  final form = GlobalKey<FormState>();
  late final controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void submit() {
    if (form.currentState!.validate()) {
      Navigator.pop(context, controller.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) => VroutDialog(
    icon: Icons.edit_outlined,
    title: Text(widget.title),
    content: SizedBox(
      width: 460,
      child: Form(
        key: form,
        child: TextFormField(
          controller: controller,
          autofocus: true,
          keyboardType: widget.number ? TextInputType.number : null,
          minLines: widget.multiline ? 4 : 1,
          maxLines: widget.multiline ? 9 : 1,
          decoration: InputDecoration(hintText: widget.hint, errorMaxLines: 3),
          validator: (value) => widget.validate?.call(value?.trim() ?? ''),
          onFieldSubmitted: widget.multiline ? null : (_) => submit(),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(uiText(context, 'Отмена', 'Cancel')),
      ),
      FilledButton(
        onPressed: submit,
        child: Text(uiText(context, 'Сохранить', 'Save')),
      ),
    ],
  );
}
