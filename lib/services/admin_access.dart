import 'package:supabase_flutter/supabase_flutter.dart';

/// appMetadata is assigned by trusted Supabase administrators, not the user.
/// UI gating is not a substitute for database RLS or ESP32 authentication.
bool isAuthorizedAdmin(User? user) =>
    user != null &&
    user.emailConfirmedAt != null &&
    user.appMetadata['role'] == 'admin';
