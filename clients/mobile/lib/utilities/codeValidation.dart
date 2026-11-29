const authCodeLength = 8;

final _codePattern = RegExp(
  '^[0-9]{$authCodeLength}'
  r'$',
);

bool isValidAuthCode(String code) => _codePattern.hasMatch(code);
