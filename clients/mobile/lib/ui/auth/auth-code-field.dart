import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../utilities/codeValidation.dart';

class AuthCodeField extends StatelessWidget {
  const AuthCodeField({
    super.key,
    required this.controller,
    required this.enabled,
    required this.decoration,
    this.style,
    this.cursorColor,
  });

  final TextEditingController controller;
  final bool enabled;
  final InputDecoration decoration;
  final TextStyle? style;
  final Color? cursorColor;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    enabled: enabled,
    decoration: decoration,
    style: style,
    cursorColor: cursorColor,
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    maxLength: authCodeLength,
    maxLengthEnforcement: MaxLengthEnforcement.enforced,
  );
}
