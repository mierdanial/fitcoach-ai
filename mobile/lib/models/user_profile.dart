class UserProfile {
  final String name;

  final int age;
  final String gender;

  final double weight;
  final double height;
  final double bmi;

  final String level;
  final int days;

  final List<String> goals;
  final String target;

  final List<String> equipment;
  final List<String> diet;

  final String injuries;

  const UserProfile({
    required this.name,
    required this.age,
    required this.gender,
    required this.weight,
    required this.height,
    required this.bmi,
    required this.level,
    required this.days,
    required this.goals,
    required this.target,
    required this.equipment,
    required this.diet,
    required this.injuries,
  });

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'age': age,
      'gender': gender,
      'weight': weight,
      'height': height,
      'bmi': bmi,
      'level': level,
      'days': days,
      'goals': goals,
      'target': target,
      'equipment': equipment,
      'diet': diet,
      'injuries': injuries,
    };
  }

  factory UserProfile.fromJson(
    Map<String, dynamic> json,
  ) {
    return UserProfile(
      name: json['name'] ?? 'Client',
      age: json['age'] ?? 22,
      gender: json['gender'] ?? 'Male',
      weight: (json['weight'] ?? 70).toDouble(),
      height: (json['height'] ?? 170).toDouble(),
      bmi: (json['bmi'] ?? 0).toDouble(),
      level: json['level'] ?? 'Beginner',
      days: json['days'] ?? 4,

      goals: List<String>.from(
        json['goals'] ?? [],
      ),

      target: json['target'] ?? '',

      equipment: List<String>.from(
        json['equipment'] ?? [],
      ),

      diet: List<String>.from(
        json['diet'] ?? [],
      ),

      injuries: json['injuries'] ?? '',
    );
  }

  static double calculateBmi(
    double weight,
    double heightCm,
  ) {
    final heightM = heightCm / 100;

    return double.parse(
      (weight / (heightM * heightM))
          .toStringAsFixed(1),
    );
  }
}