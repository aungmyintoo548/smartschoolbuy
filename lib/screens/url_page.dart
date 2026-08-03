import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smartschool/services/http/app_http_client.dart';
import '../config/app_config.dart';
import '../utils/session_manager.dart';
import '../utils/url_auto_config.dart';
import '../services/api_service.dart';
import 'login_page.dart';

class UrlPage extends StatefulWidget {
  const UrlPage({super.key});

  @override
  State<UrlPage> createState() => _UrlPageState();
}

class _UrlPageState extends State<UrlPage> {
  final TextEditingController urlController = TextEditingController();
  bool isLoading = false;
  bool isValidUrl = false;
  bool isMappingLoading = true;
  bool isMappingLoadFailed = false;
  String validationMessage = '';
  Map<String, String> _domainMappings = {};

  @override
  void initState() {
    super.initState();
    _initializeDomainMappings();
    _loadExistingUrl();
  }

  Future<void> _loadExistingUrl() async {
    try {
      final isSessionActive = await SessionManager.isSessionActive();
      if (!isSessionActive) {
        return;
      }

      final existingUrl = await SessionManager.getSchoolUrl();
      if (existingUrl.isNotEmpty && RegExp(r'^\d+$').hasMatch(existingUrl)) {
        urlController.text = existingUrl;
        await _validateUrlInput(existingUrl);
      }
    } catch (e) {
      if (kDebugMode) {
        // ignore: avoid_print
        print('UrlPage._loadExistingUrl error: $e');
      }
    }
  }

  Future<void> _initializeDomainMappings() async {
    setState(() {
      isMappingLoading = true;
      isMappingLoadFailed = false;
    });

    try {
      final localMappings = await UrlAutoConfig.getDomainMappings();
      if (localMappings.isNotEmpty) {
        setState(() {
          _domainMappings = localMappings;
          isMappingLoading = false;
          isMappingLoadFailed = false;
        });
        return;
      }

      final loaded = await UrlAutoConfig.loadDomainMappings();
      final savedMappings = await UrlAutoConfig.getDomainMappings();
      setState(() {
        _domainMappings = savedMappings;
        isMappingLoading = false;
        isMappingLoadFailed = !loaded && savedMappings.isEmpty;
      });
    } catch (e) {
      setState(() {
        _domainMappings = {};
        isMappingLoading = false;
        isMappingLoadFailed = true;
      });
      if (kDebugMode) {
        // ignore: avoid_print
        print('UrlPage._initializeDomainMappings error: $e');
      }
    }
  }

  Future<void> _validateUrlInput(String input) async {
    final enteredValue = input.trim();

    if (enteredValue.isEmpty) {
      setState(() {
        isValidUrl = false;
        validationMessage = '';
      });
      return;
    }

    if (!RegExp(r'^\d+$').hasMatch(enteredValue)) {
      setState(() {
        isValidUrl = false;
        validationMessage = 'Please enter digits only for the school key.';
      });
      return;
    }

    if (isMappingLoading) {
      setState(() {
        isValidUrl = false;
        validationMessage = 'Loading school key data...';
      });
      return;
    }

    if (_domainMappings.containsKey(enteredValue)) {
      setState(() {
        isValidUrl = true;
        validationMessage =
            'Valid school key. The domain will be resolved automatically.';
      });
      return;
    }

    if (isMappingLoadFailed) {
      setState(() {
        isValidUrl = false;
        validationMessage =
            'Unable to load school key data. Please check your connection.';
      });
      return;
    }

    setState(() {
      isValidUrl = false;
      validationMessage =
          'School key not found. Please enter a valid numeric school key.';
    });
  }

  Future<void> handleSubmit() async {
    String enteredUrl = urlController.text.trim();

    if (enteredUrl.isEmpty) {
      showError("Please enter your school key.");
      return;
    }

    if (!RegExp(r'^\d+$').hasMatch(enteredUrl)) {
      showError("Please enter digits only for the school key.");
      return;
    }

    if (isMappingLoading) {
      await _initializeDomainMappings();
    }

    if (_domainMappings.isEmpty) {
      showError(
        "Unable to load school key data. Please check your connection and try again.",
      );
      return;
    }

    final resolvedDomain =
        _domainMappings[enteredUrl] ??
        await UrlAutoConfig.getDomainForKey(enteredUrl);
    if (resolvedDomain == null || resolvedDomain.isEmpty) {
      showError(
        "School key not found. Please enter a valid numeric school key.",
      );
      return;
    }

    enteredUrl =
        resolvedDomain.startsWith('http')
            ? resolvedDomain
            : 'https://$resolvedDomain';

    if (!_isValidUrl(enteredUrl)) {
      showError(
        "The resolved school key did not return a valid URL. Please contact support.",
      );
      return;
    }

    setState(() {
      isLoading = true;
    });

    try {
      // Optionally verify connectivity before proceeding.
      final isUrlReachable = await _testUrlConnectivity(enteredUrl);
      if (!isUrlReachable) {
        showError(
          "Warning: Cannot verify connectivity to the school domain. You can still proceed, but please check the domain.",
        );
      }

      final verificationResult = await ApiService.verifySchoolRegistration(
        enteredUrl,
      );
      final isVerified = verificationResult['isVerified'] == true;
      final isNetworkError = verificationResult['isNetworkError'] == true;

      if (!isVerified) {
        final verificationMessage =
            verificationResult['message'] ??
            (isNetworkError
                ? 'Unable to verify school at the moment. Please try again later.'
                : 'The entered school key is not registered. Please verify it and try again.');

        showError(verificationMessage);
        return;
      }

      String urlToSave = enteredUrl;
      if (urlToSave.endsWith('/')) {
        urlToSave = urlToSave.substring(0, urlToSave.length - 1);
      }

      final urlSaved = await AppConfig.setBaseUrl(urlToSave);
      if (!urlSaved) {
        showError("Failed to save URL. Please try again.");
        return;
      }

      await SessionManager.initializeSession(urlToSave);

      try {
        final appConfig = await ApiService.getAppConfiguration();
        await AppConfig.saveAppConfiguration(appConfig);
        await AppConfig.getAppLogo();
        showSuccess("URL configured successfully! App settings loaded.");
      } catch (configError) {
        showSuccess(
          "URL configured successfully! You can now proceed to login.",
        );
      }

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const LoginPageUI()),
      );
    } catch (e) {
      showError("Connection error. Please check the URL and try again.");
    } finally {
      setState(() {
        isLoading = false;
      });
    }
  }

  bool _isValidUrl(String url) {
    try {
      final uri = Uri.parse(url);

      // Check if URL has proper scheme
      if (!uri.hasScheme || (uri.scheme != 'http' && uri.scheme != 'https')) {
        return false;
      }

      // Check if URL has a valid host (domain)
      if (uri.host.isEmpty) {
        return false;
      }

      // Check if host contains at least one dot (basic domain validation)
      if (!uri.host.contains('.')) {
        return false;
      }

      // Check if host doesn't end with a dot
      if (uri.host.endsWith('.')) {
        return false;
      }

      // Check if host doesn't start with a dot
      if (uri.host.startsWith('.')) {
        return false;
      }

      // Check for valid domain pattern (letters, numbers, dots, hyphens)
      final domainPattern = RegExp(
        r'^[a-zA-Z0-9]([a-zA-Z0-9\-]{0,61}[a-zA-Z0-9])?(\.[a-zA-Z0-9]([a-zA-Z0-9\-]{0,61}[a-zA-Z0-9])?)*$',
      );
      if (!domainPattern.hasMatch(uri.host)) {
        return false;
      }

      // Check if port is valid (if specified)
      if (uri.port != 0 && (uri.port < 1 || uri.port > 65535)) {
        return false;
      }

      return true;
    } catch (e) {
      return false;
    }
  }

  Future<bool> _testUrlConnectivity(String url) async {
    try {
      // Test multiple endpoints to ensure server is reachable
      final testEndpoints = [
        '$url/api/test',
        '$url/api/webservice/test',
        '$url/app',
        '$url/api/webservice/getlessonplan', // Try a real API endpoint
        url, // Test base URL directly
      ];

      for (String endpoint in testEndpoints) {
        try {
          final uri = Uri.parse(endpoint);

          // Try GET request first (simpler)
          var response = await AppHttpClient.instance
              .get(
                uri,
                headers: {
                  'Content-Type': 'application/json',
                  'Auth-Key': AppConfig.authKey,
                  'Client-Service': AppConfig.clientService,
                },
              )
              .timeout(Duration(seconds: 10));

          // If GET works, we're good
          if (response.statusCode >= 200 && response.statusCode < 600) {
            return true;
          }

          // If GET returns 405 (Method Not Allowed), try POST
          if (response.statusCode == 405) {
            response = await AppHttpClient.instance
                .post(
                  uri,
                  headers: {
                    'Content-Type': 'application/json',
                    'Auth-Key': AppConfig.authKey,
                    'Client-Service': AppConfig.clientService,
                  },
                  body: '{}', // Empty JSON body
                )
                .timeout(Duration(seconds: 10));

            if (response.statusCode >= 200 && response.statusCode < 600) {
              return true;
            }
          }
        } catch (e) {
          continue; // Try next endpoint
        }
      }

      // If all endpoints fail, try a simple ping to the base URL
      try {
        final uri = Uri.parse(url);
        final response = await AppHttpClient.instance
            .get(uri)
            .timeout(Duration(seconds: 5));

        if (response.statusCode >= 200 && response.statusCode < 600) {
          return true;
        }
      } catch (e) {}

      return false;
    } catch (e) {
      return false;
    }
  }

  void showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red),
    );
  }

  void showSuccess(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.green),
    );
  }

  @override
  void dispose() {
    urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: true,
      body: Container(
        decoration: const BoxDecoration(
          image: DecorationImage(
            image: AssetImage('assets/images/img_login_background.png'),
            fit: BoxFit.cover,
            alignment: Alignment.center,
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final screenHeight = constraints.maxHeight;
              final screenWidth = constraints.maxWidth;
              final horizontalPadding = screenWidth * 0.06;

              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight:
                        screenHeight -
                        MediaQuery.of(context).padding.top -
                        MediaQuery.of(context).padding.bottom,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Top spacing
                      SizedBox(height: screenHeight * 0.1),

                      // Book icon just above text box
                      _buildBookIcon(),
                      SizedBox(height: screenHeight * 0.04),

                      // URL input and button section
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: horizontalPadding,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildUrlField(),
                            const SizedBox(height: 8),
                            if (validationMessage.isNotEmpty)
                              Text(
                                validationMessage,
                                style: TextStyle(
                                  color: isValidUrl ? Colors.green : Colors.red,
                                  fontSize: 13,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            const SizedBox(height: 16),
                            _buildConnectButton(),
                            const SizedBox(height: 12),
                            const Text(
                              'We will verify the provided URL and store it for future logins.',
                              style: TextStyle(
                                color: Colors.black54,
                                fontSize: 13,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),

                      // Bottom spacing
                      SizedBox(height: screenHeight * 0.1),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildBookIcon() {
    return SizedBox(
      width: 80,
      height: 80,
      child: Image.asset(
        'assets/images/ic_cbs.png',
        fit: BoxFit.contain,
        errorBuilder: (context, error, stackTrace) {
          // Fallback to icon if image not found
          return Container(
            decoration: BoxDecoration(
              color: const Color(0xFFE8F5E9), // Light green background
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.menu_book,
              size: 40,
              color: Color(0xFF4CAF50), // Solid green
            ),
          );
        },
      ),
    );
  }

  Widget _buildUrlField() {
    return TextField(
      controller: urlController,
      decoration: InputDecoration(
        filled: true,
        fillColor: Colors.white,
        prefixIcon: const Icon(Icons.pin, color: Colors.black87),
        hintText: 'Enter university/school key',
        hintStyle: TextStyle(color: Colors.grey[500], fontSize: 15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
      ),
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      textInputAction: TextInputAction.done,
      onChanged: _validateUrlInput,
      style: const TextStyle(fontSize: 15, color: Colors.black87),
    );
  }

  Widget _buildConnectButton() {
    final isEnabled = !isLoading && isValidUrl;
    return Container(
      height: 50,
      decoration: BoxDecoration(
        color: isEnabled ? const Color(0xFF4CAF50) : Colors.grey[400],
        borderRadius: BorderRadius.circular(12),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: isEnabled ? handleSubmit : null,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (isLoading)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              else
                const Icon(Icons.arrow_forward, size: 20, color: Colors.white),
              const SizedBox(width: 8),
              Text(
                isLoading ? "Connecting..." : "Connect",
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  color: isEnabled ? Colors.white : Colors.grey[600],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
