import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:smartschool/services/http/app_http_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

class UrlAutoConfig {
  static const String _domainMappingsKey = 'domain_mappings';
  static const String _domainsEndpoint = 'https://uni.cbs.com.mm/api/domains';
  static const Map<String, String> _domainRequestBody = {'key': 'DIFUE9EUR9'};

  /// Check if base URL is configured and load domain mappings.
  static Future<void> ensureBaseUrl() async {
    try {
      await loadDomainMappings();
      final prefs = await SharedPreferences.getInstance();
      final baseUrl = prefs.getString('base_url') ?? '';

      if (baseUrl.isEmpty) {
        // No configured URL yet.
      } else {
        // Base URL already configured.
      }
    } catch (e) {
      if (kDebugMode) {
        // ignore: avoid_print
        print('UrlAutoConfig.ensureBaseUrl error: $e');
      }
    }
  }

  /// Fetch the school key/domain lookup table and cache it locally.
  static Future<bool> loadDomainMappings() async {
    try {
      final response = await AppHttpClient.instance.post(Uri.parse(_domainsEndpoint), body: _domainRequestBody)
          .timeout(const Duration(seconds: 15));

      if (response.statusCode != 200) {
        if (kDebugMode) {
          // ignore: avoid_print
          print(
            'UrlAutoConfig.loadDomainMappings failed with status: ${response.statusCode}',
          );
        }
        return false;
      }

      final responseBody = response.body;
      final data = jsonDecode(responseBody);

      if (data is! Map<String, dynamic>) {
        return false;
      }

      final mappings = <String, String>{};
      data.forEach((key, value) {
        if (value != null) {
          mappings[key.toString().trim()] = value.toString().trim();
        }
      });

      if (mappings.isEmpty) {
        return false;
      }

      return await setDomainMappings(mappings);
    } catch (e) {
      if (kDebugMode) {
        // ignore: avoid_print
        print('UrlAutoConfig.loadDomainMappings error: $e');
      }
      return false;
    }
  }

  static Future<bool> setDomainMappings(Map<String, String> mappings) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonValue = jsonEncode(mappings);
      return await prefs.setString(_domainMappingsKey, jsonValue);
    } catch (e) {
      return false;
    }
  }

  static Future<Map<String, String>> getDomainMappings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonValue = prefs.getString(_domainMappingsKey) ?? '';
      if (jsonValue.isEmpty) {
        return {};
      }

      final data = jsonDecode(jsonValue);
      if (data is Map<String, dynamic>) {
        return data.map(
          (key, value) => MapEntry(key.toString(), value.toString()),
        );
      }
      return {};
    } catch (e) {
      return {};
    }
  }

  static Future<String?> getDomainForKey(String key) async {
    final trimmedKey = key.trim();
    if (trimmedKey.isEmpty) {
      return null;
    }

    final mappings = await getDomainMappings();
    if (mappings.containsKey(trimmedKey)) {
      return mappings[trimmedKey];
    }

    // If mapping cache is empty, refresh and retry once.
    if (mappings.isEmpty) {
      await loadDomainMappings();
      final refreshedMappings = await getDomainMappings();
      return refreshedMappings[trimmedKey];
    }

    return null;
  }

  /// Get current URL status.
  static Future<Map<String, dynamic>> getUrlStatus() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final baseUrl = prefs.getString('base_url') ?? '';

      return {
        'configured': baseUrl.isNotEmpty,
        'base_url': baseUrl,
        'is_demo': baseUrl.contains('demo.smart-school.in'),
      };
    } catch (e) {
      return {'configured': false, 'base_url': '', 'error': e.toString()};
    }
  }
}
