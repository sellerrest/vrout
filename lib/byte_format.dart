({String number, String unit}) byteQuantity(int bytes) {
  const units = ['Б', 'КБ', 'МБ', 'ГБ', 'ТБ'];
  var value = bytes < 0 ? 0.0 : bytes.toDouble();
  var index = 0;
  while (value >= 1024 && index < units.length - 1) {
    value /= 1024;
    index++;
  }
  final digits = index == 0 || value >= 100 || value == value.roundToDouble()
      ? 0
      : 1;
  return (
    number: value.toStringAsFixed(digits).replaceAll('.', ','),
    unit: units[index],
  );
}

String formatBytes(int? bytes) {
  if (bytes == null) return '—';
  final amount = byteQuantity(bytes);
  return '${amount.number} ${amount.unit}';
}
