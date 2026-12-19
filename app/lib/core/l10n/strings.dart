import '../data/models.dart';

/// Teksty interfejsu. Język polski jest bazowy; kolejny język dodaje się,
/// tworząc klasę dziedziczącą po [AppStrings] i nadpisując teksty
/// (np. `class EnStrings extends AppStrings`), a potem wpis w [AppStrings.forLocale].
class AppStrings {
  const AppStrings();

  static AppStrings current = const AppStrings();
  static const supportedLocales = {'pl': 'Polski'};
  static AppStrings forLocale(String code) => const AppStrings();

  // Ogólne
  String get appName => 'SYNX';
  String get tagline => 'System zarządzania firmą';
  String get save => 'Zapisz';
  String get cancel => 'Anuluj';
  String get delete => 'Usuń';
  String get edit => 'Edytuj';
  String get add => 'Dodaj';
  String get close => 'Zamknij';
  String get confirm => 'Potwierdź';
  String get retry => 'Spróbuj ponownie';
  String get search => 'Szukaj';
  String get none => 'Brak';
  String get all => 'Wszystkie';
  String get more => 'Więcej';
  String get today => 'Dziś';
  String get tomorrow => 'Jutro';
  String get required => 'To pole jest wymagane';
  String get offline => 'Brak połączenia — zmiany zapiszą się po powrocie internetu';
  String get syncing => 'Synchronizacja…';
  String get readOnly => 'Masz dostęp tylko do odczytu';
  String get deletedUndo => 'Usunięto';
  String get undo => 'Cofnij';
  String get savedLocally => 'Zapisano';

  // Nawigacja
  String get navDashboard => 'Dashboard';
  String get navCalendar => 'Kalendarz';
  String get navTasks => 'Zadania';
  String get navProjects => 'Projekty';
  String get navNotes => 'Notatki';
  String get navNotifications => 'Powiadomienia';
  String get navSettings => 'Ustawienia';

  // Logowanie
  String get signIn => 'Zaloguj się';
  String get signUp => 'Załóż konto';
  String get signOut => 'Wyloguj się';
  String get email => 'Adres e-mail';
  String get password => 'Hasło';
  String get passwordRepeat => 'Powtórz hasło';
  String get fullName => 'Imię i nazwisko';
  String get companyName => 'Nazwa firmy';
  String get forgotPassword => 'Nie pamiętasz hasła?';
  String get resetPassword => 'Resetowanie hasła';
  String get newPassword => 'Nowe hasło';
  String get code => 'Kod z e-maila';
  String get invalidEmail => 'Podaj poprawny adres e-mail';
  String get passwordTooShort => 'Hasło musi mieć co najmniej 8 znaków';
  String get passwordsDiffer => 'Hasła nie są takie same';

  // Zadania
  String get newTask => 'Nowe zadanie';
  String get taskTitle => 'Nazwa zadania';
  String get description => 'Opis';
  String get dueDate => 'Do (termin)';
  String get taskStart => 'Od (opcjonalnie)';
  String get priority => 'Priorytet';
  String get status => 'Status';
  String get category => 'Kategoria';
  String get tags => 'Tagi';
  String get project => 'Projekt';
  String get assignee => 'Osoba';
  String get noProject => 'Bez projektu';
  String get nobody => 'Nikt';
  String get overdue => 'Zaległe';
  String get upcoming => 'Nadchodzące';
  String get completed => 'Zakończone';
  String get kanban => 'Kanban';
  String get list => 'Lista';

  // Kalendarz
  String get newEvent => 'Nowe wydarzenie';
  String get eventTitle => 'Nazwa wydarzenia';
  String get start => 'Od';
  String get end => 'Do';
  String get allDay => 'Cały dzień';
  String get location => 'Miejsce';
  String get important => 'Ważne';
  String get reminder => 'Przypomnienie';
  String get day => 'Dzień';
  String get week => 'Tydzień';
  String get month => 'Miesiąc';
  String get linkedTask => 'Powiązane zadanie';

  // Projekty
  String get newProject => 'Nowy projekt';
  String get projectName => 'Nazwa projektu';
  String get startDate => 'Data rozpoczęcia';
  String get endDate => 'Termin zakończenia';
  String get progress => 'Postęp';
  String get autoProgress => 'Licz postęp z zadań';
  String get overview => 'Przegląd';
  String get documents => 'Dokumenty';
  String get history => 'Historia';

  // Notatki
  String get newNote => 'Nowa notatka';
  String get noteTitle => 'Tytuł';
  String get noteContent => 'Treść notatki…';
  String get pinned => 'Przypięte';
  String get pin => 'Przypnij';
  String get unpin => 'Odepnij';

  // Etykiety wartości
  String taskStatus(TaskStatus s) => switch (s) {
    TaskStatus.todo => 'Do zrobienia',
    TaskStatus.inProgress => 'W trakcie',
    TaskStatus.done => 'Zakończone',
  };

  String priorityLabel(Priority p) => switch (p) {
    Priority.low => 'Niski',
    Priority.medium => 'Średni',
    Priority.high => 'Wysoki',
    Priority.urgent => 'Pilny',
  };

  String projectStatus(ProjectStatus s) => switch (s) {
    ProjectStatus.planned => 'Planowany',
    ProjectStatus.active => 'W realizacji',
    ProjectStatus.onHold => 'Wstrzymany',
    ProjectStatus.completed => 'Zakończony',
    ProjectStatus.cancelled => 'Anulowany',
  };

  String get coOwner => 'Współwłaściciel';

  String role(WorkspaceRole r) => switch (r) {
    WorkspaceRole.owner => 'Właściciel',
    WorkspaceRole.admin => 'Administrator',
    WorkspaceRole.member => 'Pracownik',
    WorkspaceRole.viewer => 'Obserwator',
  };

  String roleDescription(WorkspaceRole r) => switch (r) {
    WorkspaceRole.owner => 'Pełny dostęp do firmy',
    WorkspaceRole.admin => 'Zarządza zespołem, modułami i danymi',
    WorkspaceRole.member => 'Dodaje i edytuje zadania, projekty, notatki',
    WorkspaceRole.viewer => 'Tylko przegląda dane',
  };

  String categoryScope(CategoryScope s) => switch (s) {
    CategoryScope.task => 'Zadania',
    CategoryScope.event => 'Wydarzenia',
    CategoryScope.note => 'Notatki',
    CategoryScope.project => 'Projekty',
  };

  String activityAction(String action) => switch (action) {
    'created' => 'utworzył(a)',
    'deleted' => 'usunął(-ęła)',
    'completed' => 'zakończył(a)',
    'status_changed' => 'zmienił(a) status',
    _ => 'zaktualizował(a)',
  };

  String entityType(String t) => switch (t) {
    'tasks' || 'task' => 'zadanie',
    'projects' || 'project' => 'projekt',
    'events' || 'event' => 'wydarzenie',
    'notes' || 'note' => 'notatkę',
    _ => 'element',
  };
}

/// Skrót: `S.t.save`
abstract final class S {
  static AppStrings get t => AppStrings.current;
}
