import 'dart:async';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intellipilot/app/branding/branding_cubit.dart';
import 'package:intellipilot/app/di/injection.dart';
import 'package:intellipilot/app/l10n/locale_cubit.dart';
import 'package:intellipilot/app/l10n/week_start_cubit.dart';
import 'package:intellipilot/app/router/app_router.dart';
import 'package:intellipilot/app/session/session_bloc.dart';
import 'package:intellipilot/app/shell/keyboard_shortcuts.dart';
import 'package:intellipilot/app/theme/app_theme.dart';
import 'package:intellipilot/app/theme/theme_cubit.dart';
import 'package:intellipilot/app/window/window_chrome.dart';
import 'package:intellipilot/core/network/sse/me_events_service.dart';
import 'package:intellipilot/core/network/sse/me_events_session.dart';
import 'package:intellipilot/features/calls/ring/call_ringer.dart';
import 'package:intellipilot/features/compatibility/presentation/compatibility_gate.dart';
import 'package:intellipilot/features/profile/domain/profile_repository.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class IntelliPilotApp extends StatefulWidget {
  const IntelliPilotApp({super.key});

  @override
  State<IntelliPilotApp> createState() => _IntelliPilotAppState();
}

class _IntelliPilotAppState extends State<IntelliPilotApp> {
  late final _router = buildRouter(session: getIt<SessionBloc>());

  // Browsers pause the refresh timer in background tabs and while the device
  // sleeps: renew on the way back, before the page's requests need a token.
  late final AppLifecycleListener _lifecycle;

  /// Runs the personal event stream for whoever is signed in.
  MeEventsSession? _meEvents;

  static String? _tokenOf(SessionState s) => switch (s) {
    SessionAuthenticated(:final accessToken) => accessToken,
    SessionRefreshing(:final staleAccessToken) => staleAccessToken,
    _ => null,
  };

  @override
  void initState() {
    super.initState();
    if (getIt.isRegistered<MeEventsService>()) {
      final session = getIt<SessionBloc>();
      _meEvents = MeEventsSession(
        service: getIt<MeEventsService>(),
        tokens: session.stream.map(_tokenOf),
        initialToken: _tokenOf(session.state),
        whoAmI: () async =>
            (await getIt<ProfileRepository>().getProfile()).valueOrNull?.id,
      );
    }
    _lifecycle = AppLifecycleListener(
      onResume: () => getIt<SessionBloc>().renewIfStale(),
    );
    // Best-effort: fetch white-label branding from the public config endpoint.
    // The UI rebuilds with custom name/icon once it resolves; defaults hold
    // until then.
    unawaited(getIt<BrandingCubit>().load());
  }

  @override
  void dispose() {
    unawaited(_meEvents?.dispose());
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<ThemeCubit>.value(value: getIt<ThemeCubit>()),
        BlocProvider<LocaleCubit>.value(value: getIt<LocaleCubit>()),
        BlocProvider<WeekStartCubit>.value(value: getIt<WeekStartCubit>()),
        BlocProvider<BrandingCubit>.value(value: getIt<BrandingCubit>()),
      ],
      child: BlocBuilder<ThemeCubit, ThemeState>(
        builder: (context, themeState) {
          return BlocBuilder<LocaleCubit, Locale?>(
            builder: (context, locale) {
              return DynamicColorBuilder(
                builder: (lightDynamic, darkDynamic) {
                  final useDynamic = themeState.useDynamic;
                  final brandName = context
                      .watch<BrandingCubit>()
                      .state
                      .appName;
                  return MaterialApp.router(
                    onGenerateTitle: (ctx) =>
                        brandName ?? AppLocalizations.of(ctx).appTitle,
                    debugShowCheckedModeBanner: false,
                    theme: AppTheme.light(
                      seedColor: themeState.seedColor,
                      dynamicScheme: useDynamic ? lightDynamic : null,
                    ),
                    darkTheme: AppTheme.dark(
                      seedColor: themeState.seedColor,
                      dynamicScheme: useDynamic ? darkDynamic : null,
                    ),
                    themeMode: themeState.mode,
                    locale: locale,
                    localizationsDelegates:
                        AppLocalizations.localizationsDelegates,
                    supportedLocales: AppLocalizations.supportedLocales,
                    routerConfig: _router,
                    builder: (context, child) {
                      // Applied here (below Localizations, after the intl
                      // data has loaded) so every date picker app-wide lays
                      // its calendar out from the preferred week start.
                      WeekStartCubit.applyToLocale(
                        Localizations.localeOf(context),
                        context.watch<WeekStartCubit>().state,
                      );
                      // Above the router, so an incompatible client cannot
                      // reach any screen by deep link — but inside the
                      // MaterialApp, so the notice is themed and localised.
                      return BareWindowFrame(
                        child: CompatibilityGate(
                          child: GlobalShortcutsShell(
                            router: _router,
                            child: _meEvents != null
                                ? CallRinger(
                                    service: getIt<MeEventsService>(),
                                    userId: _meEvents!.userId,
                                    onOpenCall: (id, projectId) => _router.go(
                                      Routes.meetingCallFor(
                                        id,
                                        contextProjectId: projectId,
                                      ),
                                    ),
                                    child: child ?? const SizedBox.shrink(),
                                  )
                                : child ?? const SizedBox.shrink(),
                          ),
                        ),
                      );
                    },
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
