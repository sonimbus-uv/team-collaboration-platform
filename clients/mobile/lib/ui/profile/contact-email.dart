import 'package:flutter/material.dart';

import '../../data/auth/auth-repository.dart';
import '../../ViewModels/profile/contactEmailViewModel.dart';
import '../auth/auth-code-field.dart';

class ContactEmailScreen extends StatefulWidget {
  const ContactEmailScreen({super.key, required this.repository});
  final AuthRepository repository;
  @override
  State<ContactEmailScreen> createState() => _ContactEmailScreenState();
}

class _ContactEmailScreenState extends State<ContactEmailScreen> {
  late final model = ContactEmailViewModel(widget.repository);
  final address = TextEditingController();
  final code = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await model.load();
    if (mounted) address.text = model.contact?.pending ?? '';
  }

  @override
  void dispose() {
    model.dispose();
    address.dispose();
    code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final contact = model.contact;
      return Scaffold(
        appBar: AppBar(title: const Text('Correo de contacto')),
        body: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (model.busy) const LinearProgressIndicator(),
            if (contact == null && !model.busy)
              OutlinedButton(
                onPressed: _load,
                child: const Text('Volver a consultar'),
              ),
            if (contact != null && contact.verified)
              ListTile(
                title: Text(contact.email!),
                subtitle: const Text('Verificado'),
              ),
            if (contact != null && !contact.verified) ...[
              if (contact.pending != null)
                Text('Pendiente de verificar: ${contact.pending}'),
              if (!model.hasAttempt) ...[
                TextField(
                  controller: address,
                  enabled: !model.busy,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Correo de contacto',
                  ),
                ),
                ElevatedButton(
                  onPressed: model.busy
                      ? null
                      : () {
                          code.clear();
                          model.request(address.text);
                        },
                  child: const Text('Enviar código'),
                ),
              ] else ...[
                AuthCodeField(
                  controller: code,
                  enabled: !model.busy,
                  decoration: const InputDecoration(
                    labelText: 'Código de verificación',
                  ),
                ),
                ElevatedButton(
                  onPressed: model.busy ? null : () => model.verify(code.text),
                  child: const Text('Verificar correo'),
                ),
                OutlinedButton(
                  onPressed: model.busy
                      ? null
                      : () {
                          code.clear();
                          model.resend();
                        },
                  child: const Text('Reenviar código'),
                ),
                TextButton(
                  onPressed: model.busy ? null : model.editAddress,
                  child: const Text('Revisar dirección'),
                ),
              ],
            ],
            if (model.message != null) Text(model.message!),
          ],
        ),
      );
    },
  );
}
