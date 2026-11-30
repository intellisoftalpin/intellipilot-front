import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/features/admin/data/dtos/call_settings_dtos.dart';
import 'package:intellipilot/features/admin/domain/admin_repository.dart';

sealed class AdminCallsState extends Equatable {
  const AdminCallsState();
  @override
  List<Object?> get props => const [];
}

final class AdminCallsLoading extends AdminCallsState {
  const AdminCallsLoading();
}

final class AdminCallsFailed extends AdminCallsState {
  const AdminCallsFailed(this.failure);
  final AppFailure failure;
  @override
  List<Object?> get props => [failure];
}

final class AdminCallsLoaded extends AdminCallsState {
  const AdminCallsLoaded({required this.settings, this.saving = false});
  final CallSettings settings;
  final bool saving;

  @override
  List<Object?> get props => [settings, saving];
}

/// The instance's call (LiveKit) configuration.
class AdminCallsCubit extends Cubit<AdminCallsState> {
  AdminCallsCubit(this._repo) : super(const AdminCallsLoading());
  final AdminRepository _repo;

  Future<void> load() async {
    emit(const AdminCallsLoading());
    final res = await _repo.getCallSettings();
    if (isClosed) return;
    res.when(
      ok: (s) => emit(AdminCallsLoaded(settings: s)),
      err: (f) => emit(AdminCallsFailed(f)),
    );
  }

  /// Saves [req]. Returns the failure, or null on success.
  Future<AppFailure?> save(UpdateCallSettingsRequest req) async {
    final cur = state;
    if (cur is AdminCallsLoaded) {
      emit(AdminCallsLoaded(settings: cur.settings, saving: true));
    }
    final res = await _repo.updateCallSettings(req);
    if (isClosed) return null;
    return res.when(
      ok: (s) {
        emit(AdminCallsLoaded(settings: s));
        return null;
      },
      err: (f) {
        if (cur is AdminCallsLoaded) {
          emit(AdminCallsLoaded(settings: cur.settings));
        }
        return f;
      },
    );
  }

  /// Tries [req] against the media server. Null when the request itself
  /// failed.
  Future<CallSettingsTestResult?> test(UpdateCallSettingsRequest req) async =>
      (await _repo.testCallSettings(req)).valueOrNull;
}
