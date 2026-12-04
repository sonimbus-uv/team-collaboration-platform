bool isValidAuthPassword(String password) =>
    !(password.runes.length < 8 ||
        password.runes.length > 128 ||
        !RegExp(r'\p{Lu}', unicode: true).hasMatch(password) ||
        !RegExp(r'\p{Ll}', unicode: true).hasMatch(password) ||
        !RegExp(r'[0-9]').hasMatch(password) ||
        !RegExp(r'[^\p{L}\p{N}]', unicode: true).hasMatch(password));
