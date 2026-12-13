(function (global) {
  'use strict';

  // Display-only localization. Native actions, option values and technical logs
  // remain the original data. Catalogs ship in the signed, offline UI package.
  const catalogs = global.TaC9LanguageCatalogs || {};
  const virtualizationCopy = {
    es: {
      'No - virtualization off': 'No - virtualización desactivada',
      'Yes enables supported Windows protections for Vanguard and lets its installed service start when needed. After restarting, use VALORANT Checker to see which requirements still need attention. No disables the Windows hypervisor, VBS, Memory Integrity and Hyper-V services after restart. BIOS settings are unchanged.': 'Sí activa las protecciones de Windows compatibles con Vanguard y permite iniciar su servicio instalado cuando se necesite. Después de reiniciar, usa el verificador de VALORANT para ver qué requisitos siguen pendientes. No desactiva el hipervisor de Windows, VBS, la integridad de memoria y los servicios de Hyper-V tras reiniciar. La configuración de la BIOS se conserva.',
      'Windows virtualization settings are preserved; use Toolbox Valorant Ready to enable them.': 'Los ajustes de virtualización de Windows se conservan; usa Valorant Ready de Toolbox para activarlos.',
      'The Windows hypervisor, VBS, Memory Integrity and Hyper-V services will be disabled after restart.': 'El hipervisor de Windows, VBS, la integridad de memoria y los servicios de Hyper-V se desactivarán tras reiniciar.',
      'This reduces Windows protection and affects Hyper-V, WSL2 and virtualization tools.': 'Esto reduce la protección de Windows y afecta a Hyper-V, WSL2 y las herramientas de virtualización.',
      'BIOS virtualization, Secure Boot and TPM are not changed.': 'La virtualización del BIOS, el arranque seguro y el TPM no se modifican.',
      'Locked or managed settings are skipped.': 'Los ajustes bloqueados o administrados se omiten.'
    },
    pt: {
      'No - virtualization off': 'Não - virtualização desativada',
      'Yes enables supported Windows protections for Vanguard and lets its installed service start when needed. After restarting, use VALORANT Checker to see which requirements still need attention. No disables the Windows hypervisor, VBS, Memory Integrity and Hyper-V services after restart. BIOS settings are unchanged.': 'Sim ativa as proteções do Windows compatíveis com o Vanguard e permite iniciar o serviço instalado quando necessário. Após reiniciar, use o verificador do VALORANT para ver quais requisitos ainda precisam de atenção. Não desativa o hipervisor do Windows, o VBS, a integridade da memória e os serviços do Hyper-V após reiniciar. As configurações do BIOS são preservadas.',
      'Windows virtualization settings are preserved; use Toolbox Valorant Ready to enable them.': 'As configurações de virtualização do Windows são preservadas; use Valorant Ready no Toolbox para ativá-las.',
      'The Windows hypervisor, VBS, Memory Integrity and Hyper-V services will be disabled after restart.': 'O hipervisor do Windows, VBS, a integridade da memória e os serviços do Hyper-V serão desativados após reiniciar.',
      'This reduces Windows protection and affects Hyper-V, WSL2 and virtualization tools.': 'Isso reduz a proteção do Windows e afeta Hyper-V, WSL2 e ferramentas de virtualização.',
      'BIOS virtualization, Secure Boot and TPM are not changed.': 'A virtualização do BIOS, a inicialização segura e o TPM não são alterados.',
      'Locked or managed settings are skipped.': 'Configurações bloqueadas ou gerenciadas são ignoradas.'
    },
    fr: {
      'No - virtualization off': 'Non - virtualisation désactivée',
      'Yes enables supported Windows protections for Vanguard and lets its installed service start when needed. After restarting, use VALORANT Checker to see which requirements still need attention. No disables the Windows hypervisor, VBS, Memory Integrity and Hyper-V services after restart. BIOS settings are unchanged.': 'Oui active les protections Windows compatibles avec Vanguard et permet à son service installé de démarrer à la demande. Après le redémarrage, utilisez le vérificateur VALORANT pour consulter les prérequis restants. Non désactive l’hyperviseur Windows, la VBS, l’intégrité de la mémoire et les services Hyper-V après le redémarrage. Les paramètres du BIOS sont conservés.',
      'Windows virtualization settings are preserved; use Toolbox Valorant Ready to enable them.': 'Les paramètres de virtualisation Windows sont conservés ; utilisez Valorant Ready dans Toolbox pour les activer.',
      'The Windows hypervisor, VBS, Memory Integrity and Hyper-V services will be disabled after restart.': 'L’hyperviseur Windows, VBS, l’intégrité de la mémoire et les services Hyper-V seront désactivés après redémarrage.',
      'This reduces Windows protection and affects Hyper-V, WSL2 and virtualization tools.': 'Cela réduit la protection de Windows et affecte Hyper-V, WSL2 et les outils de virtualisation.',
      'BIOS virtualization, Secure Boot and TPM are not changed.': 'La virtualisation du BIOS, le démarrage sécurisé et le TPM ne sont pas modifiés.',
      'Locked or managed settings are skipped.': 'Les paramètres verrouillés ou gérés sont ignorés.'
    },
    de: {
      'No - virtualization off': 'Nein - Virtualisierung aus',
      'Yes enables supported Windows protections for Vanguard and lets its installed service start when needed. After restarting, use VALORANT Checker to see which requirements still need attention. No disables the Windows hypervisor, VBS, Memory Integrity and Hyper-V services after restart. BIOS settings are unchanged.': 'Ja aktiviert die auf diesem PC unterstützten Windows-Schutzfunktionen für Vanguard. Der installierte Vanguard-Dienst kann bei Bedarf starten. Nach dem Neustart zeigt die VALORANT-Prüfung offene Anforderungen an. Nein deaktiviert nach dem Neustart den Windows-Hypervisor, VBS, die Speicherintegrität und die Hyper-V-Dienste. Die BIOS-Einstellungen bleiben erhalten.',
      'Windows virtualization settings are preserved; use Toolbox Valorant Ready to enable them.': 'Die Windows-Virtualisierungseinstellungen bleiben erhalten; verwenden Sie Valorant Ready in der Toolbox, um sie zu aktivieren.',
      'The Windows hypervisor, VBS, Memory Integrity and Hyper-V services will be disabled after restart.': 'Der Windows-Hypervisor, VBS, Speicherintegrität und Hyper-V-Dienste werden nach dem Neustart deaktiviert.',
      'This reduces Windows protection and affects Hyper-V, WSL2 and virtualization tools.': 'Dies verringert den Windows-Schutz und wirkt sich auf Hyper-V, WSL2 und Virtualisierungswerkzeuge aus.',
      'BIOS virtualization, Secure Boot and TPM are not changed.': 'BIOS-Virtualisierung, Secure Boot und TPM werden nicht geändert.',
      'Locked or managed settings are skipped.': 'Gesperrte oder verwaltete Einstellungen werden übersprungen.'
    },
    ar: {
      'No - virtualization off': 'لا - المحاكاة الافتراضية معطلة',
      'Yes enables supported Windows protections for Vanguard and lets its installed service start when needed. After restarting, use VALORANT Checker to see which requirements still need attention. No disables the Windows hypervisor, VBS, Memory Integrity and Hyper-V services after restart. BIOS settings are unchanged.': 'يُفعّل الخيار «نعم» وسائل حماية Windows المدعومة لـ Vanguard ويسمح بتشغيل خدمته المثبّتة عند الحاجة. بعد إعادة التشغيل، استخدم فاحص VALORANT لمعرفة المتطلبات المتبقية. يعطّل الخيار «لا» برنامج تشغيل الأجهزة الظاهرية في Windows وVBS وتكامل الذاكرة وخدمات Hyper-V بعد إعادة التشغيل. تبقى إعدادات BIOS كما هي.',
      'Windows virtualization settings are preserved; use Toolbox Valorant Ready to enable them.': 'يتم الحفاظ على إعدادات المحاكاة الافتراضية في Windows؛ استخدم Valorant Ready في Toolbox لتمكينها.',
      'The Windows hypervisor, VBS, Memory Integrity and Hyper-V services will be disabled after restart.': 'سيتم تعطيل برنامج مراقبة الأجهزة الافتراضية في Windows وVBS وتكامل الذاكرة وخدمات Hyper-V بعد إعادة التشغيل.',
      'This reduces Windows protection and affects Hyper-V, WSL2 and virtualization tools.': 'يقلل هذا من حماية Windows ويؤثر على Hyper-V وWSL2 وأدوات المحاكاة الافتراضية.',
      'BIOS virtualization, Secure Boot and TPM are not changed.': 'لا يتم تغيير المحاكاة الافتراضية في BIOS أو التمهيد الآمن أو TPM.',
      'Locked or managed settings are skipped.': 'يتم تخطي الإعدادات المقفلة أو المُدارة.'
    }
  };
  Object.entries(virtualizationCopy).forEach(([code, copy]) => Object.assign(catalogs[code] || {}, copy));
  const npiAccessLabels = [
    'No license key required. Import and save only the settings included in the bundled TaC9 NVIDIA profile.',
    'No license key is required. TaC9 will import and save only the settings included in the bundled NVIDIA profile.',
    'Protected actions require a key. COD, Socials, and NVIDIA profile apply are free.'
  ];
  const npiAccessCopy = {
    es: [
      'No se requiere clave de licencia. Importa y guarda únicamente los ajustes del perfil NVIDIA incluido con TaC9.',
      'No se requiere clave de licencia. TaC9 importará y guardará únicamente los ajustes incluidos en el perfil NVIDIA suministrado.',
      'Las acciones protegidas requieren una clave. COD, Redes sociales y la aplicación del perfil NVIDIA son gratuitos.'
    ],
    pt: [
      'Não é necessária uma chave de licença. Importe e salve apenas as configurações incluídas no perfil NVIDIA fornecido pelo TaC9.',
      'Não é necessária uma chave de licença. O TaC9 importará e salvará apenas as configurações incluídas no perfil NVIDIA fornecido.',
      'As ações protegidas exigem uma chave. COD, Redes sociais e a aplicação do perfil NVIDIA são gratuitos.'
    ],
    fr: [
      'Aucune clé de licence requise. Importez et enregistrez uniquement les paramètres du profil NVIDIA fourni avec TaC9.',
      'Aucune clé de licence requise. TaC9 importera et enregistrera uniquement les paramètres du profil NVIDIA fourni.',
      'Les actions protégées nécessitent une clé. COD, Réseaux sociaux et l’application du profil NVIDIA sont gratuits.'
    ],
    de: [
      'Kein Lizenzschlüssel erforderlich. Nur die Einstellungen des mitgelieferten TaC9-NVIDIA-Profils importieren und speichern.',
      'Kein Lizenzschlüssel erforderlich. TaC9 importiert und speichert nur die Einstellungen des mitgelieferten NVIDIA-Profils.',
      'Geschützte Aktionen erfordern einen Schlüssel. COD, soziale Netzwerke und das Anwenden des NVIDIA-Profils sind kostenlos.'
    ],
    ar: [
      'لا يلزم مفتاح ترخيص. استيراد وحفظ الإعدادات الموجودة فقط في ملف NVIDIA المرفق مع TaC9.',
      'لا يلزم مفتاح ترخيص. سيستورد TaC9 ويحفظ الإعدادات الموجودة فقط في ملف NVIDIA المرفق.',
      'تتطلب الإجراءات المحمية مفتاحًا. COD وروابط التواصل الاجتماعي وتطبيق ملف NVIDIA مجانية.'
    ]
  };
  Object.entries(npiAccessCopy).forEach(([code, values]) => npiAccessLabels.forEach((label, index) => { if (catalogs[code]) catalogs[code][label] = values[index]; }));
  const npiProfileLabels = [
    'Applying bundled TaC9 NVIDIA profile',
    'Only settings from the bundled TaC9 NVIDIA profile are imported and saved.',
    'Driver check', 'Profile check', 'Import', 'Save', 'Complete',
    'Checking the installed NVIDIA driver.',
    'Checking the bundled NVIDIA profile.',
    'Importing only the settings included in the bundled TaC9 profile.',
    'Saving the imported NVIDIA profile settings.',
    'Confirming that the profile import and save completed.',
    'The operation finishes after NVAPI confirms the profile import and save.',
    'NVIDIA profile applied',
    'Bundled NVIDIA profile imported and saved'
  ];
  const npiProfileCopy = {
    es: [
      'Aplicando el perfil NVIDIA incluido con TaC9',
      'Solo se importan y guardan los ajustes del perfil NVIDIA incluido con TaC9.',
      'Comprobar controlador', 'Comprobar perfil', 'Importar', 'Guardar', 'Completar',
      'Comprobando el controlador NVIDIA instalado.',
      'Comprobando el perfil NVIDIA incluido.',
      'Importando únicamente los ajustes incluidos en el perfil TaC9 suministrado.',
      'Guardando los ajustes del perfil NVIDIA importado.',
      'Confirmando que la importación y el guardado del perfil han finalizado.',
      'La operación finaliza cuando NVAPI confirma la importación y el guardado del perfil.',
      'Perfil NVIDIA aplicado',
      'Perfil NVIDIA incluido importado y guardado'
    ],
    pt: [
      'Aplicando o perfil NVIDIA fornecido pelo TaC9',
      'Somente as configurações do perfil NVIDIA fornecido pelo TaC9 são importadas e salvas.',
      'Verificar driver', 'Verificar perfil', 'Importar', 'Salvar', 'Concluir',
      'Verificando o driver NVIDIA instalado.',
      'Verificando o perfil NVIDIA incluído.',
      'Importando apenas as configurações incluídas no perfil TaC9 fornecido.',
      'Salvando as configurações do perfil NVIDIA importado.',
      'Confirmando que a importação e o salvamento do perfil foram concluídos.',
      'A operação termina após a NVAPI confirmar a importação e o salvamento do perfil.',
      'Perfil NVIDIA aplicado',
      'Perfil NVIDIA incluído importado e salvo'
    ],
    fr: [
      'Application du profil NVIDIA fourni avec TaC9',
      'Seuls les paramètres du profil NVIDIA fourni avec TaC9 sont importés et enregistrés.',
      'Vérifier le pilote', 'Vérifier le profil', 'Importer', 'Enregistrer', 'Terminer',
      'Vérification du pilote NVIDIA installé.',
      'Vérification du profil NVIDIA fourni.',
      'Importation des seuls paramètres du profil TaC9 fourni.',
      'Enregistrement des paramètres du profil NVIDIA importé.',
      'Confirmation de la fin de l’importation et de l’enregistrement du profil.',
      'L’opération se termine lorsque NVAPI confirme l’importation et l’enregistrement du profil.',
      'Profil NVIDIA appliqué',
      'Profil NVIDIA fourni importé et enregistré'
    ],
    de: [
      'Mitgeliefertes TaC9-NVIDIA-Profil wird angewendet',
      'Nur die Einstellungen des mitgelieferten TaC9-NVIDIA-Profils werden importiert und gespeichert.',
      'Treiber prüfen', 'Profil prüfen', 'Importieren', 'Speichern', 'Abschließen',
      'Installierter NVIDIA-Treiber wird geprüft.',
      'Mitgeliefertes NVIDIA-Profil wird geprüft.',
      'Nur die Einstellungen des mitgelieferten TaC9-Profils werden importiert.',
      'Importierte NVIDIA-Profileinstellungen werden gespeichert.',
      'Abschluss des Profilimports und Speicherns wird bestätigt.',
      'Der Vorgang endet, sobald NVAPI den Profilimport und das Speichern bestätigt.',
      'NVIDIA-Profil angewendet',
      'Mitgeliefertes NVIDIA-Profil importiert und gespeichert'
    ],
    ar: [
      'جارٍ تطبيق ملف NVIDIA المرفق مع TaC9',
      'يتم استيراد وحفظ الإعدادات الموجودة فقط في ملف NVIDIA المرفق مع TaC9.',
      'فحص برنامج التشغيل', 'فحص الملف', 'استيراد', 'حفظ', 'إكمال',
      'جارٍ فحص برنامج تشغيل NVIDIA المثبت.',
      'جارٍ فحص ملف NVIDIA المرفق.',
      'جارٍ استيراد الإعدادات الموجودة فقط في ملف TaC9 المرفق.',
      'جارٍ حفظ إعدادات ملف NVIDIA المستورد.',
      'جارٍ تأكيد اكتمال استيراد الملف وحفظه.',
      'تنتهي العملية بعد أن تؤكد NVAPI استيراد الملف وحفظه.',
      'تم تطبيق ملف NVIDIA',
      'تم استيراد ملف NVIDIA المرفق وحفظه'
    ]
  };
  Object.entries(npiProfileCopy).forEach(([code, values]) => npiProfileLabels.forEach((label, index) => { if (catalogs[code]) catalogs[code][label] = values[index]; }));
  const cleanupLabels = ['Cleanup', 'TaC9 Cleanup', 'Scan this PC', 'Scan again', 'Scan first', 'Clean selected', 'Clear selection', 'Recommended', 'Recommended Cleanup', 'GPU & Game Shaders', 'Review / Deep Cleanup', 'Open folder', 'Last cleanup results', 'Selected cleanup', 'Scanning', 'Cleaning', 'Ready to review', 'Needs attention', 'Choose what to clean', 'Clean the selected categories?'];
  const cleanupCopy = {
    es: ['Limpieza', 'Limpieza TaC9', 'Analizar este equipo', 'Volver a analizar', 'Analizar primero', 'Limpiar seleccionados', 'Borrar selección', 'Recomendados', 'Limpieza recomendada', 'Sombreadores de GPU y juegos', 'Revisión / Limpieza profunda', 'Abrir carpeta', 'Resultados de la última limpieza', 'Limpieza seleccionada', 'Analizando', 'Limpiando', 'Listo para revisar', 'Requiere atención', 'Elige qué limpiar', '¿Limpiar las categorías seleccionadas?'],
    pt: ['Limpeza', 'Limpeza TaC9', 'Analisar este PC', 'Analisar novamente', 'Analisar primeiro', 'Limpar selecionados', 'Limpar seleção', 'Recomendados', 'Limpeza recomendada', 'Shaders de GPU e jogos', 'Revisão / Limpeza profunda', 'Abrir pasta', 'Resultados da última limpeza', 'Limpeza selecionada', 'Analisando', 'Limpando', 'Pronto para revisar', 'Precisa de atenção', 'Escolha o que limpar', 'Limpar as categorias selecionadas?'],
    fr: ['Nettoyage', 'Nettoyage TaC9', 'Analyser ce PC', 'Analyser à nouveau', 'Analyser d’abord', 'Nettoyer la sélection', 'Effacer la sélection', 'Recommandés', 'Nettoyage recommandé', 'Shaders du GPU et des jeux', 'Vérification / Nettoyage approfondi', 'Ouvrir le dossier', 'Résultats du dernier nettoyage', 'Nettoyage sélectionné', 'Analyse en cours', 'Nettoyage en cours', 'Prêt à vérifier', 'Attention requise', 'Choisissez quoi nettoyer', 'Nettoyer les catégories sélectionnées ?'],
    de: ['Bereinigung', 'TaC9 Bereinigung', 'Diesen PC prüfen', 'Erneut prüfen', 'Zuerst prüfen', 'Auswahl bereinigen', 'Auswahl aufheben', 'Empfohlen', 'Empfohlene Bereinigung', 'GPU- und Spiel-Shader', 'Prüfung / Erweiterte Bereinigung', 'Ordner öffnen', 'Letzte Bereinigungsergebnisse', 'Ausgewählte Bereinigung', 'Wird geprüft', 'Wird bereinigt', 'Bereit zur Prüfung', 'Aufmerksamkeit erforderlich', 'Zu bereinigende Elemente wählen', 'Ausgewählte Kategorien bereinigen?'],
    ar: ['التنظيف', 'تنظيف TaC9', 'فحص هذا الكمبيوتر', 'الفحص مجددًا', 'الفحص أولًا', 'تنظيف المحدد', 'إلغاء التحديد', 'الموصى به', 'التنظيف الموصى به', 'مظللات الرسومات والألعاب', 'المراجعة / التنظيف العميق', 'فتح المجلد', 'نتائج التنظيف الأخير', 'التنظيف المحدد', 'جارٍ الفحص', 'جارٍ التنظيف', 'جاهز للمراجعة', 'يحتاج إلى الانتباه', 'اختر ما تريد تنظيفه', 'هل تريد تنظيف الفئات المحددة؟']
  };
  Object.entries(cleanupCopy).forEach(([code, values]) => cleanupLabels.forEach((label, index) => { if (catalogs[code]) catalogs[code][label] = values[index]; }));
  const languages = Object.freeze({ en: 'English', es: 'Español', pt: 'Português', fr: 'Français', de: 'Deutsch', ar: 'العربية' });
  // These slots carry English grammar only, never device data or counts.
  // Localized catalogs use neutral count labels and do not reuse the English s.
  const grammarSlots = {
    '{0} critical item{1}': ['1'],
    '{0} fixed volume{1} · {2} physical device{3}': ['1', '3'],
    '{0} high-confidence candidate{1}': ['1'],
    '{0} item{1} need review': ['1'],
    '{0} module{1} detected': ['1'],
    '{0} relevant event{1}': ['1']
  };
  const storageKey = 'tac9.suite.language';
  const normalize = value => String(value == null ? '' : value).replace(/\s+/g, ' ').trim();
  const ignored = 'script,style,svg,code,pre,textarea,[contenteditable="true"],[data-i18n-skip],.operation-log,.console,.log-output';
  const texts = new WeakMap();
  const attributes = new WeakMap();
  const images = new WeakMap();
  const pending = new Set();
  const resultCache = new Map();
  let locale = 'en';
  let templates = [];
  let reverse = new Map();
  let folded = new Map();
  let fragments = new Map();
  let queued = false;

  try {
    const saved = global.localStorage.getItem(storageKey);
    if (Object.hasOwn(languages, saved) && (saved === 'en' || catalogs[saved])) locale = saved;
  } catch (_) { /* A restricted WebView can still switch languages for this session. */ }

  function configure() {
    resultCache.clear();
    reverse = new Map();
    folded = new Map();
    fragments = new Map();
    templates = [];
    const catalog = catalogs[locale] || {};
    Object.entries(catalog).forEach(([source, translated]) => {
      if (!folded.has(source.toLowerCase())) folded.set(source.toLowerCase(), translated);
      if (!/\{\d+\}/.test(source) && /^[A-Za-z]/.test(source)) {
        const first = source[0].toLowerCase();
        if (!fragments.has(first)) fragments.set(first, []);
        fragments.get(first).push({ source, translated });
      }
      if (source !== translated && !reverse.has(translated)) reverse.set(translated, source);
      const placeholders = [...source.matchAll(/\{(\d+)\}/g)];
      if (!placeholders.length || source.replace(/\{\d+\}/g, '').replace(/[^a-z]/gi, '').length < 4) return;
      let pattern = '^';
      let offset = 0;
      const grammar = grammarSlots[source] || [];
      placeholders.forEach(match => {
        pattern += source.slice(offset, match.index).replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + (grammar.includes(match[1]) ? '(s?)' : '(.*?)');
        offset = match.index + match[0].length;
      });
      pattern += source.slice(offset).replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '$';
      templates.push({ regex: new RegExp(pattern), translated, grammar, keys: placeholders.map(match => match[1]), weight: source.length - placeholders.length * 3 });
    });
    templates.sort((a, b) => b.weight - a.weight);
    fragments.forEach(list => list.sort((a, b) => b.source.length - a.source.length));
    document.documentElement.lang = locale;
    document.documentElement.dir = locale === 'ar' ? 'rtl' : 'ltr';
    document.documentElement.dataset.suiteLanguage = locale;
  }

  function translateFragments(source) {
    let remaining = source;
    let translated = '';
    let matches = 0;
    // Concatenated confirmation paragraphs consist of known literal fragments.
    // Require complete coverage; never partially translate an unknown message.
    while (remaining && matches < 40) {
      const separator = remaining.match(/^[\s.,!?;:()"“”'’–—-]+/);
      if (separator) { translated += separator[0]; remaining = remaining.slice(separator[0].length); }
      if (!remaining) break;
      const lower = remaining.toLowerCase();
      const match = (fragments.get(lower[0]) || []).find(entry => lower.startsWith(entry.source.toLowerCase()) && !/[A-Za-z0-9]/.test(remaining[entry.source.length] || ''));
      if (!match) return undefined;
      translated += match.translated;
      remaining = remaining.slice(match.source.length);
      matches++;
    }
    return !remaining && matches ? translated : undefined;
  }

  function t(value, parameters) {
    const original = String(value == null ? '' : value);
    const key = normalize(original);
    const catalog = catalogs[locale] || {};
    let translated = catalog[key] === undefined ? folded.get(key.toLowerCase()) : catalog[key];
    if (translated === undefined && locale !== 'en') {
      if (resultCache.has(key)) translated = resultCache.get(key);
      else {
        // Only known complete UI templates match. Never translate arbitrary
        // substrings inside paths, device names or registry identifiers.
        // Numbering is presentation, not part of the control's translated name.
        const numbered = key.match(/^(\d{1,3} - )(.+)$/);
        if (numbered && catalog[numbered[2]]) translated = numbered[1] + catalog[numbered[2]];
        // A generic "Apply {0}." template must not swallow a translated multi-sentence warning.
        if (translated === undefined && /[.!?]\s+\S/.test(key)) translated = translateFragments(key);
        for (const template of translated === undefined ? templates : []) {
          const match = template.regex.exec(key);
          if (!match) continue;
          const values = {};
          template.keys.forEach((id, index) => { values[id] = template.grammar.includes(id) ? '' : catalog[match[index + 1]] || translateFragments(match[index + 1]) || match[index + 1]; });
          translated = template.translated.replace(/\{(\d+)\}/g, (token, id) => values[id] === undefined ? token : values[id]);
          break;
        }
        if (translated === undefined) translated = translateFragments(key);
        if (resultCache.size > 4096) resultCache.clear();
        resultCache.set(key, translated === undefined ? key : translated);
      }
    }
    if (translated === undefined) translated = key;
    if (parameters) translated = translated.replace(/\{(\d+)\}/g, (token, id) => parameters[id] === undefined ? token : String(parameters[id]));
    if (translated === key && !parameters) return original;
    return (original.match(/^\s*/)[0]) + translated + (original.match(/\s*$/)[0]);
  }

  function originalText(node) {
    if (!node) return '';
    if (node.nodeType === Node.TEXT_NODE) {
      const record = texts.get(node);
      return record && node.nodeValue === record.rendered ? record.source : node.nodeValue;
    }
    if (node.dataset && node.dataset.i18nTitleSource && node.querySelector(':scope > .tac9-title-svg')) return node.dataset.i18nTitleSource;
    return Array.from(node.childNodes || []).map(originalText).join('');
  }

  function titleSource(host, value) {
    const source = normalize(value);
    if (host.dataset.i18nTitleSource && source === host.dataset.tac9TitleValue) return host.dataset.i18nTitleSource;
    return reverse.get(source) || source;
  }

  function translateText(node) {
    const host = node.parentElement;
    if (!host || host.closest(ignored + ',[data-tac9-title-text]')) return;
    const previous = texts.get(node);
    const source = previous && node.nodeValue === previous.rendered ? previous.source : node.nodeValue;
    if (!normalize(source)) return;
    const rendered = t(source);
    texts.set(node, { source, rendered });
    // Options without an explicit value use their label as their action value.
    // Freeze the original value before translating their visible text.
    if (host.tagName === 'OPTION' && !host.hasAttribute('value')) host.setAttribute('value', host.value);
    if (node.nodeValue !== rendered) node.nodeValue = rendered;
  }

  function translateAttributes(host) {
    if (host.closest(ignored) || host.hasAttribute('data-tac9-title-text')) return;
    const records = attributes.get(host) || {};
    ['title', 'placeholder', 'aria-label', 'alt'].forEach(name => {
      if (!host.hasAttribute(name)) return;
      const value = host.getAttribute(name);
      const previous = records[name];
      const source = previous && value === previous.rendered ? previous.source : value;
      const rendered = t(source);
      records[name] = { source, rendered };
      if (value !== rendered) host.setAttribute(name, rendered);
    });
    attributes.set(host, records);
  }

  function localizeWordmark(image, host) {
    if (!host || !image) return;
    let record = images.get(image);
    const previous = attributes.get(image);
    const source = previous && previous.alt && image.alt === previous.alt.rendered ? previous.alt.source : image.alt;
    if (!record) {
      const label = document.createElement('span');
      label.className = 'suite-localized-wordmark';
      host.append(label);
      host.classList.add('suite-wordmark-host');
      record = { label, source };
      images.set(image, record);
    }
    record.source = source;
    if (global.TaC9TitleText) global.TaC9TitleText.attachTarget(record.label, { text: source });
    else record.label.textContent = t(source);
  }

  function translateTree(root) {
    if (!root || !root.isConnected) return;
    if (root.nodeType === Node.TEXT_NODE) return translateText(root);
    if (root.nodeType !== Node.ELEMENT_NODE || root.closest(ignored)) return;
    translateAttributes(root);
    if (root.matches('img.nav-wordmark')) localizeWordmark(root, root.parentElement);
    else if (root.matches('img') && root.parentElement.matches('.wordmark-trace-host')) localizeWordmark(root, root.parentElement);
    Array.from(root.childNodes).forEach(translateTree);
  }

  function refresh() {
    configure();
    document.querySelectorAll('[data-tac9-title-text]').forEach(host => {
      if (global.TaC9TitleText && host.dataset.i18nTitleSource) global.TaC9TitleText.buildTitle(host, host.dataset.i18nTitleSource, true);
    });
    if (document.body) translateTree(document.body);
    const select = document.getElementById('suiteLanguage');
    if (select) { select.value = locale; select.setAttribute('aria-label', t('Language')); }
    document.dispatchEvent(new CustomEvent('tac9:languagechange', { detail: { language: locale, direction: locale === 'ar' ? 'rtl' : 'ltr' } }));
    if (locale === 'ar' && document.fonts) {
      document.fonts.load('800 62px "TaC9 Arabic"').then(() => {
        document.querySelectorAll('[data-tac9-title-text]').forEach(host => global.TaC9TitleText && global.TaC9TitleText.buildTitle(host, host.dataset.i18nTitleSource, true));
      });
    }
  }

  function setLanguage(value) {
    const next = Object.hasOwn(languages, value) && (value === 'en' || catalogs[value]) ? value : 'en';
    if (locale === next) return;
    locale = next;
    try { global.localStorage.setItem(storageKey, locale); } catch (_) { /* Session-only preference. */ }
    refresh();
  }

  function flush() {
    queued = false;
    const roots = Array.from(pending);
    pending.clear();
    roots.forEach(root => {
      // Newly inserted UI is processed once, not a full scan on each sensor tick.
      if (!roots.some(other => other !== root && other.contains && other.contains(root))) translateTree(root);
    });
  }

  function start() {
    const select = document.getElementById('suiteLanguage');
    if (select) select.addEventListener('change', event => setLanguage(event.target.value));
    const observer = new MutationObserver(records => {
      records.forEach(record => {
        const host = record.target.nodeType === Node.ELEMENT_NODE ? record.target : record.target.parentElement;
        if (!host || host.closest(ignored)) return;
        if (record.type === 'childList') record.addedNodes.forEach(node => pending.add(node));
        else pending.add(record.target);
      });
      if (!queued && pending.size) { queued = true; global.requestAnimationFrame(flush); }
    });
    observer.observe(document.body, { childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: ['title', 'placeholder', 'aria-label', 'alt'] });
    refresh();
  }

  configure();
  global.TaC9I18n = Object.freeze({ t, originalText, titleSource, localizeWordmark, setLanguage, refresh, languages, get language() { return locale; } });
  global.addEventListener('storage', event => { if (event.key === storageKey) setLanguage(event.newValue); });
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start, { once: true });
  else start();
})(window);
