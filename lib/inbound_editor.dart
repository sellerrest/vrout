import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'glass_select.dart';
import 'package:flutter/services.dart';

import 'routing.dart';
import 'theme.dart';
import 'vrout_dialog.dart';

class InboundEditor extends StatefulWidget {
  const InboundEditor({
    super.key,
    required this.initial,
    required this.validatePort,
  });

  final ProxyInbound initial;
  final Future<String?> Function(ProxyInbound) validatePort;

  @override
  State<InboundEditor> createState() => _InboundEditorState();
}

class _InboundEditorState extends State<InboundEditor> {
  final form = GlobalKey<FormState>();
  late String name = widget.initial.name;
  late String address = widget.initial.address;
  late String port = widget.initial.port == 0 ? '' : '${widget.initial.port}';
  late String username = widget.initial.username;
  late String password = widget.initial.password;
  late InboundProtocol protocol = widget.initial.protocol;
  bool showPassword = false;
  bool checking = false;
  String? error;

  Future<void> submit() async {
    if (checking || !form.currentState!.validate()) return;
    final inbound = ProxyInbound(
      id: widget.initial.id,
      name: name.trim(),
      protocol: protocol,
      address: InternetAddress.tryParse(address.trim())!.address,
      port: int.parse(port),
      username: username.trim(),
      password: password,
    );
    setState(() {
      checking = true;
      error = null;
    });
    final failure = await widget.validatePort(inbound);
    if (!mounted) return;
    if (failure == null) {
      Navigator.pop(context, inbound);
    } else {
      setState(() {
        checking = false;
        error = failure;
      });
    }
  }

  @override
  Widget build(BuildContext context) => VroutDialog(
    title: Text(
      widget.initial.port == 0 ? 'Добавить вход' : 'Редактировать вход',
    ),
    icon: Icons.lan_outlined,
    content: IgnorePointer(
      ignoring: checking,
      child: ExcludeFocus(
        excluding: checking,
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                autofocus: true,
                initialValue: name,
                maxLength: 60,
                decoration: const InputDecoration(labelText: 'Название входа'),
                onChanged: (value) => name = value,
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Введите название.'
                    : null,
              ),
              const SizedBox(height: 8),
              GlassSelect<InboundProtocol>(
                initialValue: protocol,
                decoration: const InputDecoration(labelText: 'Протокол'),
                items: [
                  for (final item in InboundProtocol.values)
                    DropdownMenuItem(value: item, child: Text(item.label)),
                ],
                onChanged: (value) => setState(() => protocol = value!),
              ),
              const SizedBox(height: 14),
              TextFormField(
                initialValue: address,
                decoration: const InputDecoration(
                  labelText: 'Адрес прослушивания',
                  hintText: '127.0.0.1',
                  helperText:
                      '127.0.0.1 — этот ПК. 0.0.0.0 — все IPv4-интерфейсы.',
                  helperMaxLines: 2,
                ),
                onChanged: (value) => address = value,
                validator: (value) =>
                    InternetAddress.tryParse(value?.trim() ?? '') == null
                    ? 'Укажите IPv4 или IPv6.'
                    : null,
              ),
              const SizedBox(height: 14),
              TextFormField(
                initialValue: port,
                decoration: const InputDecoration(labelText: 'Порт'),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (value) => port = value,
                onFieldSubmitted: (_) => submit(),
                validator: (value) {
                  final parsed = int.tryParse(value ?? '');
                  return parsed != null && parsed >= 1 && parsed <= 65535
                      ? null
                      : 'Укажите порт от 1 до 65535.';
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                initialValue: username,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: 'Логин'),
                onChanged: (value) => username = value,
                validator: (_) {
                  final login = username.trim();
                  if (login.isEmpty && password.isNotEmpty) {
                    return 'Укажите логин.';
                  }
                  if (protocol == InboundProtocol.http && login.contains(':')) {
                    return 'Уберите двоеточие из логина.';
                  }
                  if (protocol == InboundProtocol.socks &&
                      utf8.encode(login).length > 255) {
                    return 'Логин SOCKS5 должен занимать до 255 байт.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                initialValue: password,
                obscureText: !showPassword,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'Пароль',
                  suffixIcon: IconButton(
                    tooltip: showPassword ? 'Скрыть пароль' : 'Показать пароль',
                    onPressed: () =>
                        setState(() => showPassword = !showPassword),
                    icon: Icon(
                      showPassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                  ),
                ),
                onChanged: (value) => password = value,
                onFieldSubmitted: (_) => submit(),
                validator: (_) {
                  if (password.isEmpty && username.trim().isNotEmpty) {
                    return 'Укажите пароль.';
                  }
                  if (protocol == InboundProtocol.socks &&
                      utf8.encode(password).length > 255) {
                    return 'Пароль SOCKS5 должен занимать до 255 байт.';
                  }
                  return null;
                },
              ),
              if (error case final message?) ...[
                const SizedBox(height: 10),
                Text(message, style: caption.copyWith(color: Palette.red)),
              ],
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Отмена'),
      ),
      FilledButton(
        onPressed: checking ? null : submit,
        child: Text(checking ? 'Проверяем порт…' : 'Сохранить'),
      ),
    ],
  );
}
