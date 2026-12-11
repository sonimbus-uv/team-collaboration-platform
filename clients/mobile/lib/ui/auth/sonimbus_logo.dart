import 'package:flutter/material.dart';

class SonimbusLogo extends StatelessWidget {
  const SonimbusLogo({super.key});

  @override
  Widget build(BuildContext context) {
    final variant = Theme.of(context).brightness == Brightness.dark
        ? 'dark'
        : 'light';
    return Center(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.asset(
          'assets/branding/sonimbus-$variant.jpeg',
          width: 208,
          height: 112,
          fit: BoxFit.cover,
          cacheWidth: 624,
          semanticLabel: 'Sonimbus',
        ),
      ),
    );
  }
}
