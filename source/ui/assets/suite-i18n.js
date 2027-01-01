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
  const personalSecurityLabels = [
    'Yes enables supported Vanguard protections. No keeps your current virtualization and Memory Integrity settings. BIOS settings stay unchanged.',
    'Enable supported Vanguard protections, including Memory Integrity and virtualization-based security where compatible. Allow required services to start. Restart and run VALORANT Checker to verify.',
    'Keep your current Windows hypervisor, VBS, Memory Integrity and Hyper-V service settings.',
    'Windows Security keeps your Microsoft Defender sample submission setting.',
    'Disable printing services. Set Downloaded Maps Manager (MapsBroker) to Manual where present. Windows Search follows your choice above.'
  ];
  const personalSecurityCopy = {
    es: [
      'Elige Sí para activar las protecciones compatibles con Vanguard o No para conservar la configuración actual de virtualización e integridad de memoria. La BIOS no cambia.',
      'Activa los ajustes compatibles de Vanguard, incluida la integridad de memoria y la seguridad basada en virtualización cuando sean compatibles. Permite iniciar los servicios necesarios. Reinicia y vuelve a comprobar el equipo con el verificador de VALORANT.',
      'Conserva los ajustes actuales del hipervisor de Windows, VBS, integridad de memoria y servicios de Hyper-V.',
      'Seguridad de Windows conserva la configuración de envío de muestras de Microsoft Defender.',
      'Desactiva los servicios de impresión. Configura MapsBroker en Manual si está instalado. Windows Search respeta tu selección anterior.'
    ],
    pt: [
      'Escolha Sim para ativar as proteções compatíveis com o Vanguard ou Não para manter as configurações atuais de virtualização e integridade da memória. O BIOS não muda.',
      'Ative as proteções compatíveis com o Vanguard, incluindo integridade da memória e segurança baseada em virtualização quando disponíveis. Permita iniciar os serviços necessários. Reinicie e confira no verificador do VALORANT.',
      'Mantenha as configurações atuais do hipervisor do Windows, VBS, integridade da memória e serviços do Hyper-V.',
      'A Segurança do Windows mantém a configuração de envio de amostras do Microsoft Defender.',
      'Desative os serviços de impressão. Defina o MapsBroker como Manual se instalado. O Windows Search segue a opção acima.'
    ],
    fr: [
      'Oui active les protections compatibles avec Vanguard. Non conserve les réglages de virtualisation et d’intégrité de la mémoire. Le BIOS reste inchangé.',
      'Activer les protections compatibles avec Vanguard, dont l’intégrité de la mémoire et la sécurité basée sur la virtualisation si disponibles. Autoriser le démarrage des services requis. Redémarrer puis lancer la vérification VALORANT.',
      'Conserver les réglages actuels de l’hyperviseur Windows, de VBS, de l’intégrité de la mémoire et des services Hyper-V.',
      'Sécurité Windows conserve le paramètre d’envoi d’échantillons de Microsoft Defender.',
      'Désactiver les services d’impression. Régler MapsBroker sur Manuel si disponible. Windows Search suit votre sélection ci-dessus.'
    ],
    de: [
      'Ja aktiviert unterstützte Vanguard-Schutzfunktionen. Nein behält die aktuellen Einstellungen für Virtualisierung und Speicherintegrität bei. Das BIOS bleibt unverändert.',
      'Unterstützte Vanguard-Schutzfunktionen aktivieren, einschließlich Speicherintegrität und virtualisierungsbasierter Sicherheit, sofern kompatibel. Erforderliche Dienste dürfen starten. Nach einem Neustart die VALORANT-Prüfung ausführen.',
      'Aktuelle Einstellungen für den Windows-Hypervisor, VBS, Speicherintegrität und Hyper-V-Dienste beibehalten.',
      'Die Einstellung zur Beispielübermittlung an Microsoft Defender bleibt unverändert.',
      'Druckdienste deaktivieren. MapsBroker, sofern vorhanden, auf Manuell setzen. Windows Search folgt der obigen Auswahl.'
    ],
    ar: [
      'يؤدي اختيار نعم إلى تفعيل وسائل الحماية المدعومة في Vanguard. يحافظ اختيار لا على إعدادات المحاكاة الافتراضية وتكامل الذاكرة الحالية. لا تتغير إعدادات BIOS.',
      'تفعيل وسائل حماية Vanguard المدعومة، بما فيها تكامل الذاكرة والأمان المستند إلى المحاكاة الافتراضية عند التوافق. السماح ببدء الخدمات اللازمة. أعد التشغيل ثم شغّل أداة فحص VALORANT للتحقق.',
      'الاحتفاظ بالإعدادات الحالية لبرنامج مراقبة الأجهزة الافتراضية في Windows وVBS وتكامل الذاكرة وخدمات Hyper-V.',
      'يحتفظ أمن Windows بإعداد إرسال العينات الحالي في Microsoft Defender.',
      'تعطيل خدمات الطباعة وضبط MapsBroker على يدوي إن وُجد. يتبع Windows Search اختيارك أعلاه.'
    ]
  };
  Object.entries(personalSecurityCopy).forEach(([code, copy]) => {
    if (catalogs[code]) personalSecurityLabels.forEach((label, index) => { catalogs[code][label] = copy[index]; });
  });
  // Keep the initial settings consent separate from the optional maintenance prompts.
  const personalLabels = [
    'Yes', 'No', 'Enable Windows Search indexing?', 'Do you use Xbox or Game Pass?', 'What this does',
    'Run Recommended Debloat?', 'Run Recommended Cleanup?',
    'TaC9 will save your settings and verify a new Windows restore point before applying the preset.',
    'Xbox apps, services, captures, invitations and multiplayer network settings retain their current state. Printing and hibernation will be disabled.',
    'Printing, hibernation and IPv6 will be disabled. Some VPNs and IPv6-only connections may lose access.',
    'Explorer folder views will reset. On supported Windows editions, the Suite turns off Recall snapshot saving by policy and leaves the optional feature installed. Windows can delete existing Recall history when the policy takes effect.',
    'After Windows finishes, you can choose Recommended Debloat and Recommended Cleanup separately. Neither runs without your approval.',
    'Restore cannot recover saved folder views or deleted Recall history.'
  ];
  const personalCopy = {
    es: [
      'Sí', 'No', '¿Activar la indización de Windows Search?', '¿Usas Xbox o Game Pass?', 'Qué hace esta opción',
      '¿Ejecutar la desinstalación recomendada?', '¿Ejecutar la limpieza recomendada?',
      'Antes de aplicar el perfil, TaC9 guardará tus ajustes y verificará un nuevo punto de restauración de Windows.',
      'Se conservarán los ajustes de las aplicaciones, servicios, capturas, invitaciones y red multijugador de Xbox. Se desactivarán la impresión y la hibernación.',
      'Se desactivarán la impresión, la hibernación e IPv6. Algunas VPN y conexiones solo IPv6 pueden perder el acceso.',
      'Se restablecerán las vistas de carpetas del Explorador. En las ediciones compatibles de Windows, la Suite desactiva mediante una directiva el guardado de instantáneas de Recall y mantiene instalada la característica opcional. Windows puede borrar el historial de Recall cuando la directiva entra en vigor.',
      'Cuando Windows termine, podrás elegir por separado la desinstalación recomendada y la limpieza recomendada. Ninguna se ejecutará sin tu autorización.',
      'Restaurar no recupera las vistas de carpetas guardadas ni el historial de Recall eliminado.'
    ],
    pt: [
      'Sim', 'Não', 'Ativar a indexação do Windows Search?', 'Você usa Xbox ou Game Pass?', 'O que essa opção faz',
      'Executar a remoção recomendada de aplicativos?', 'Executar a limpeza recomendada?',
      'Antes de aplicar o perfil, o TaC9 salvará suas configurações e verificará um novo ponto de restauração do Windows.',
      'Os aplicativos, serviços, capturas, convites e configurações de rede multijogador do Xbox serão mantidos. A impressão e a hibernação serão desativadas.',
      'A impressão, a hibernação e o IPv6 serão desativados. Algumas VPNs e conexões somente IPv6 podem perder o acesso.',
      'As exibições de pastas do Explorador serão redefinidas. Nas edições compatíveis do Windows, o Suite usa uma política para desativar o salvamento de instantâneos do Recall e mantém o recurso opcional instalado. O Windows pode excluir o histórico do Recall quando essa política entrar em vigor.',
      'Quando o Windows terminar, você poderá escolher a remoção recomendada de aplicativos e a limpeza recomendada separadamente. Nenhuma delas será executada sem sua aprovação.',
      'A restauração não recupera as exibições de pastas salvas nem o histórico excluído do Recall.'
    ],
    fr: [
      'Oui', 'Non', 'Activer l’indexation de Windows Search ?', 'Utilisez-vous Xbox ou le Game Pass ?', 'Effets de ce réglage',
      'Lancer la désinstallation recommandée ?', 'Lancer le nettoyage recommandé ?',
      'Avant d’appliquer le profil, TaC9 enregistrera vos paramètres et vérifiera un nouveau point de restauration Windows.',
      'Les applications, les services, les captures, les invitations et les paramètres réseau multijoueur Xbox seront conservés. L’impression et la mise en veille prolongée seront désactivées.',
      'L’impression, la mise en veille prolongée et IPv6 seront désactivés. Certains VPN et les connexions IPv6 uniquement risquent de perdre l’accès.',
      'Les affichages de dossiers de l’Explorateur seront réinitialisés. Sur les éditions compatibles de Windows, la Suite désactive l’enregistrement des instantanés de Rappel par stratégie et conserve la fonctionnalité facultative installée. Windows peut supprimer l’historique de Rappel à l’entrée en vigueur de cette stratégie.',
      'Une fois les réglages Windows terminés, vous pourrez choisir séparément la désinstallation recommandée et le nettoyage recommandé. Votre accord est requis pour chaque opération.',
      'La restauration ne récupère ni les affichages de dossiers enregistrés ni l’historique supprimé de Rappel.'
    ],
    de: [
      'Ja', 'Nein', 'Indizierung für Windows Search aktivieren?', 'Nutzt du Xbox oder Game Pass?', 'Was sich ändert',
      'Empfohlene Apps entfernen?', 'Empfohlene Bereinigung starten?',
      'Vor dem Anwenden des Profils speichert TaC9 deine Einstellungen und überprüft einen neuen Windows-Wiederherstellungspunkt.',
      'Xbox-Apps, Dienste, Aufnahmen, Einladungen und Netzwerkeinstellungen für den Mehrspielermodus bleiben erhalten. Drucken und Ruhezustand werden deaktiviert.',
      'Drucken, Ruhezustand und IPv6 werden deaktiviert. Einige VPNs und reine IPv6-Verbindungen können den Zugriff verlieren.',
      'Die Ordneransichten im Explorer werden zurückgesetzt. In unterstützten Windows-Editionen deaktiviert die Suite per Richtlinie das Speichern von Recall-Momentaufnahmen. Das optionale Feature bleibt installiert. Windows kann den Recall-Verlauf löschen, wenn die Richtlinie wirksam wird.',
      'Anschließend kannst du einzeln entscheiden, ob du die empfohlenen Apps entfernen und die empfohlene Bereinigung ausführen möchtest. Für jeden Schritt ist deine Zustimmung erforderlich.',
      'Die Wiederherstellung kann gespeicherte Ordneransichten und den gelöschten Recall-Verlauf nicht zurückholen.'
    ],
    ar: [
      'نعم', 'لا', 'هل تريد تمكين فهرسة بحث Windows؟', 'هل تستخدم Xbox أو Game Pass؟', 'ما الذي سيتغير؟',
      'هل تريد إزالة التطبيقات الموصى بإزالتها؟', 'هل تريد تشغيل التنظيف الموصى به؟',
      'سيحفظ TaC9 إعداداتك ويتحقق من وجود نقطة استعادة جديدة في Windows قبل تطبيق الإعدادات المسبقة.',
      'ستبقى تطبيقات Xbox وخدماته ولقطاته ودعواته وإعدادات شبكة اللعب الجماعي كما هي. سيتم تعطيل الطباعة والإسبات.',
      'سيتم تعطيل الطباعة والإسبات وIPv6. قد ينقطع الاتصال ببعض شبكات VPN والاتصالات التي تعتمد على IPv6 فقط.',
      'ستُعاد طرق عرض المجلدات في مستكشف الملفات إلى الإعدادات الافتراضية. في إصدارات Windows المدعومة، يعطّل التطبيق حفظ لقطات Recall عبر النهج مع إبقاء الميزة الاختيارية مثبّتة. قد يحذف Windows سجل Recall عند سريان النهج.',
      'بعد انتهاء Windows، يمكنك اختيار إزالة التطبيقات الموصى بإزالتها والتنظيف الموصى به كلًّا على حدة. لن يُنفَّذ أي منهما دون موافقتك.',
      'لا يمكن للاستعادة استرجاع طرق عرض المجلدات المحفوظة أو سجل Recall المحذوف.'
    ]
  };
  Object.entries(personalCopy).forEach(([code, values]) => personalLabels.forEach((label, index) => { if (catalogs[code]) catalogs[code][label] = values[index]; }));
  // The warning dialogs use separate text nodes around <kbd> commands. Translate
  // each surrounding fragment explicitly, preserving the shortcut and executable.
  const riskCopy = [
    ['Use at your own risk',
      'Uso bajo tu responsabilidad', 'Use por sua conta e risco', 'Utilisation à vos risques et périls', 'Nutzung auf eigene Gefahr', 'الاستخدام على مسؤوليتك الخاصة'],
    ['Only continue if you know how to undo a change or use System Restore. Individual tweaks don’t create a restore point for you.',
      'Continúa solo si sabes deshacer un cambio o usar Restaurar sistema. Los ajustes individuales no crean puntos de restauración.',
      'Só continue se souber desfazer uma alteração ou usar a Restauração do Sistema. Os ajustes individuais não criam pontos de restauração.',
      'Continuez uniquement si vous savez annuler une modification ou utiliser la restauration du système. Les réglages individuels ne créent pas de point de restauration.',
      'Fahre nur fort, wenn du Änderungen rückgängig machen oder die Systemwiederherstellung verwenden kannst. Einzelne Anpassungen erstellen keinen Wiederherstellungspunkt.',
      'تابع فقط إذا كنت تعرف كيفية التراجع عن تغيير أو استخدام استعادة النظام. لا تنشئ التعديلات الفردية نقطة استعادة.'],
    ['Before you change anything',
      'Antes de cambiar nada', 'Antes de alterar qualquer configuração', 'Avant toute modification', 'Vor der ersten Änderung', 'قبل إجراء أي تغيير'],
    ['Search Start for “Create a restore point”. Turn on System Protection for your Windows drive and choose Create.',
      'Busca «Crear un punto de restauración» en Inicio. Activa la protección del sistema para la unidad de Windows y selecciona «Crear».',
      'Procure «Criar um ponto de restauração» em Iniciar. Ative a proteção do sistema na unidade do Windows e selecione «Criar».',
      'Recherchez « Créer un point de restauration » dans Démarrer. Activez la protection du système pour le lecteur Windows et sélectionnez « Créer ».',
      'Suche im Startmenü nach „Wiederherstellungspunkt erstellen“. Aktiviere den Computerschutz für das Windows-Laufwerk und wähle „Erstellen“.',
      'ابحث في قائمة «ابدأ» عن «إنشاء نقطة استعادة». شغّل حماية النظام لمحرك أقراص Windows واختر «إنشاء».'],
    ['Undo one tweak',
      'Deshacer un ajuste', 'Desfazer um ajuste', 'Annuler un réglage', 'Eine Anpassung rückgängig machen', 'التراجع عن تعديل واحد'],
    ['Open its menu and choose Restore original if a saved value is available. Delete tweak removes the override and uses the Windows default. Your previous setting may be different.',
      'Si hay un valor guardado, abre el menú del ajuste y elige «Restaurar original». «Eliminar ajuste» vuelve al valor predeterminado de Windows, que puede ser distinto del anterior.',
      'Se houver um valor salvo, abra o menu do ajuste e escolha «Restaurar original». «Excluir ajuste» volta ao padrão do Windows, que pode ser diferente da configuração anterior.',
      'Si une valeur est enregistrée, ouvrez le menu du réglage et choisissez « Restaurer l\'original ». « Supprimer le réglage » rétablit la valeur par défaut de Windows, qui peut différer de la valeur précédente.',
      'Öffne das Menü der Anpassung und wähle „Original wiederherstellen“, falls ein Wert gespeichert ist. „Anpassung entfernen“ stellt den Windows-Standard wieder her. Dieser kann von deiner vorherigen Einstellung abweichen.',
      'افتح قائمة التعديل واختر «استعادة الأصل» إذا كانت هناك قيمة محفوظة. يعيد «حذف التعديل» إعداد Windows الافتراضي الذي قد يختلف عن إعدادك السابق.'],
    ['Go back to a restore point',
      'Volver a un punto de restauración', 'Voltar a um ponto de restauração', 'Revenir à un point de restauration', 'Zu einem Wiederherstellungspunkt zurückkehren', 'الرجوع إلى نقطة استعادة'],
    ['Press', 'Pulsa', 'Pressione', 'Appuyez sur', 'Drücke', 'اضغط على'],
    [', enter', ', escribe', ', digite', ', saisissez', ', gib', '، وأدخل'],
    ['and choose a restore point from before the change.',
      'y selecciona un punto de restauración anterior al cambio.',
      'e escolha um ponto de restauração anterior à alteração.',
      'et sélectionnez un point de restauration antérieur à la modification.',
      'ein und wähle einen Wiederherstellungspunkt vor der Änderung.',
      'واختر نقطة استعادة تسبق التغيير.'],
    ['I understand the risks and know how to revert my changes.',
      'Entiendo los riesgos y sé cómo deshacer mis cambios.',
      'Entendo os riscos e sei como desfazer minhas alterações.',
      'Je comprends les risques et je sais comment annuler mes modifications.',
      'Ich verstehe die Risiken und weiß, wie ich meine Änderungen rückgängig mache.',
      'أفهم المخاطر وأعرف كيف أتراجع عن التغييرات التي أجريها.'],
    ['Go back', 'Volver', 'Voltar', 'Retour', 'Zurück', 'رجوع'],
    ['Continue', 'Continuar', 'Continuar', 'Continuer', 'Weiter', 'متابعة'],
    ['Before you make changes',
      'Antes de hacer cambios', 'Antes de fazer alterações', 'Avant de modifier votre PC', 'Bevor du Änderungen vornimmst', 'قبل إجراء التغييرات'],
    ['Do not continue unless you know how to restore your PC to its previous state. Back up important files first.',
      'No continúes si no sabes cómo devolver el equipo a su estado anterior. Primero haz una copia de seguridad de los archivos importantes.',
      'Só continue se souber restaurar o PC ao estado anterior. Primeiro faça backup dos arquivos importantes.',
      'Ne continuez que si vous savez restaurer votre PC à son état antérieur. Sauvegardez d’abord vos fichiers importants.',
      'Fahre nur fort, wenn du den vorherigen Zustand deines PCs wiederherstellen kannst. Sichere zuerst deine wichtigen Dateien.',
      'لا تتابع إلا إذا كنت تعرف كيف تعيد الكمبيوتر إلى حالته السابقة. انسخ ملفاتك المهمة احتياطيًا أولاً.'],
    ['How to restore Windows',
      'Cómo restaurar Windows', 'Como restaurar o Windows', 'Restaurer Windows', 'Windows wiederherstellen', 'كيفية استعادة Windows'],
    ['Press Windows + R, enter',
      'Pulsa Windows + R, escribe', 'Pressione Windows + R, digite', 'Appuyez sur Windows + R, saisissez', 'Drücke Windows + R, gib', 'اضغط على Windows + R، وأدخل'],
    ['and press Enter.',
      'y pulsa Entrar.', 'e pressione Enter.', 'et appuyez sur Entrée.', 'ein und drücke die Eingabetaste.', 'واضغط على Enter.'],
    ['How to turn on System Protection',
      'Cómo activar la protección del sistema', 'Como ativar a proteção do sistema', 'Activer la protection du système', 'Computerschutz aktivieren', 'كيفية تشغيل حماية النظام'],
    ['Restore point check failed. How to turn on System Protection',
      'No se pudo verificar el punto de restauración. Cómo activar la protección del sistema',
      'Não foi possível verificar o ponto de restauração. Como ativar a proteção do sistema',
      'Échec de la vérification du point de restauration. Activer la protection du système',
      'Der Wiederherstellungspunkt konnte nicht bestätigt werden. Computerschutz aktivieren',
      'تعذر التحقق من نقطة الاستعادة. كيفية تشغيل حماية النظام'],
    ['Select your Windows drive (usually C:), then choose',
      'Selecciona la unidad de Windows (normalmente C:) y elige',
      'Selecione a unidade do Windows (geralmente C:) e escolha',
      'Sélectionnez le lecteur Windows (généralement C:), puis cliquez sur',
      'Wähle dein Windows-Laufwerk (meist C:) und dann',
      'حدد محرك أقراص Windows (عادةً C:) ثم اختر'],
    ['Configure', 'Configurar', 'Configurar', 'Configurer', 'Konfigurieren', 'تكوين'],
    ['Choose', 'Selecciona', 'Selecione', 'Choisissez', 'Wähle', 'اختر'],
    ['Turn on system protection',
      'Activar protección del sistema', 'Ativar a proteção do sistema', 'Activer la protection du système', 'Computerschutz aktivieren', 'تشغيل حماية النظام'],
    [', then', ', luego', ', depois', ', puis', ', dann', '، ثم'],
    ['and', 'y', 'e', 'et', 'und', 'و'],
    ['If protection is already on, check free disk space and the Windows message in the activity log. Windows may limit how often it creates restore points. Retry when ready.',
      'Si la protección ya está activa, comprueba el espacio libre y el mensaje de Windows en el registro de actividad. Windows puede limitar la frecuencia de creación de puntos de restauración. Vuelve a intentarlo cuando puedas.',
      'Se a proteção já estiver ativa, verifique o espaço livre e a mensagem do Windows no registro de atividades. O Windows pode limitar a frequência de criação de pontos de restauração. Tente de novo quando puder.',
      'Si la protection est déjà active, vérifiez l’espace disponible et le message Windows dans le journal d’activité. Windows peut limiter la fréquence de création des points de restauration. Réessayez ensuite.',
      'Ist der Schutz bereits aktiv, prüfe den freien Speicherplatz und die Windows-Meldung im Aktivitätsprotokoll. Windows kann die Häufigkeit der Wiederherstellungspunkte begrenzen. Versuche es anschließend erneut.',
      'إذا كانت الحماية مفعلة بالفعل، فتحقق من المساحة المتاحة ورسالة Windows في سجل النشاط. قد يحد Windows من تكرار إنشاء نقاط الاستعادة. أعد المحاولة عند الاستعداد.'],
    ['and press Enter. Choose a restore point from before the changes and follow the prompts.',
      'y pulsa Entrar. Selecciona un punto de restauración anterior a los cambios y sigue las instrucciones.',
      'e pressione Enter. Escolha um ponto de restauração anterior às alterações e siga as instruções.',
      'et appuyez sur Entrée. Choisissez un point de restauration antérieur aux modifications et suivez les instructions.',
      'ein und drücke die Eingabetaste. Wähle einen Wiederherstellungspunkt vor den Änderungen und folge den Anweisungen.',
      'واضغط على Enter. اختر نقطة استعادة تسبق التغييرات واتبع التعليمات.'],
    ['How to undo Personal Settings',
      'Cómo deshacer los ajustes personales', 'Como desfazer as configurações pessoais', 'Annuler les réglages personnels', 'Persönliche Einstellungen rückgängig machen', 'كيفية التراجع عن الإعدادات الشخصية'],
    ['Open Optimization Suite → TaC9 Personal Settings → Restore Personal Settings backup.',
      'Abre Suite de optimización → Ajustes personales de TaC9 → Restaurar copia de los ajustes personales.',
      'Abra Suíte de otimização → Configurações pessoais do TaC9 → Restaurar backup das configurações pessoais.',
      'Ouvrez Suite d’optimisation → TaC9 Personal Settings → Restaurer la sauvegarde Personal Settings.',
      'Öffne Optimierungs-Suite → TaC9 Personal Settings → Personal Settings-Sicherung wiederherstellen.',
      'افتح حزمة التحسين ← إعدادات TaC9 الشخصية ← استعادة نسخة الإعدادات الشخصية الاحتياطية.'],
    ['A restore point does not recover deleted personal files. Removed apps may need to be reinstalled.',
      'Un punto de restauración no recupera archivos personales eliminados. Puede que tengas que reinstalar las aplicaciones eliminadas.',
      'Um ponto de restauração não recupera arquivos pessoais excluídos. Pode ser necessário reinstalar os aplicativos removidos.',
      'Un point de restauration ne récupère pas les fichiers personnels supprimés. Vous devrez peut-être réinstaller les applications supprimées.',
      'Ein Wiederherstellungspunkt stellt gelöschte persönliche Dateien nicht wieder her. Entfernte Apps musst du eventuell neu installieren.',
      'لا تستعيد نقطة الاستعادة الملفات الشخصية المحذوفة. قد تحتاج إلى إعادة تثبيت التطبيقات التي أزيلت.'],
    ['I know how to restore my PC and use TaC9 Suite at my own risk.',
      'Sé cómo restaurar mi equipo y uso TaC9 Suite bajo mi responsabilidad.',
      'Sei como restaurar meu PC e uso o TaC9 Suite por minha conta e risco.',
      'Je sais restaurer mon PC et j’utilise TaC9 Suite à mes risques et périls.',
      'Ich weiß, wie ich meinen PC wiederherstelle, und nutze TaC9 Suite auf eigene Gefahr.',
      'أعرف كيفية استعادة الكمبيوتر وأستخدم TaC9 Suite على مسؤوليتي الخاصة.'],
    ['Exit Suite', 'Salir de la Suite', 'Sair da Suíte', 'Quitter la Suite', 'Suite beenden', 'الخروج من الحزمة'],
    ['The Suite could not confirm your choice. Try again or exit.',
      'No se pudo confirmar tu elección. Vuelve a intentarlo o sal de la Suite.',
      'Não foi possível confirmar a escolha. Tente novamente ou saia.',
      'Impossible de confirmer votre choix. Réessayez ou quittez la Suite.',
      'Deine Auswahl konnte nicht bestätigt werden. Versuche es erneut oder beende die Suite.',
      'تعذر تأكيد اختيارك. حاول مجددًا أو اخرج من الحزمة.']
  ];
  for (const [label, es, pt, fr, de, ar] of riskCopy) {
    for (const [code, value] of Object.entries({ es, pt, fr, de, ar })) {
      if (catalogs[code] && !catalogs[code][label]) catalogs[code][label] = value;
    }
  }
  // Individual tweaks, including menu labels and both footer variants.
  const tweakEffectsCopy = [
    ["Turn on Windows Game Mode when you play a game.",
      "Activa el Modo de juego de Windows cuando juegues.",
      "Ative o Modo de Jogo do Windows ao jogar.",
      "Activez le mode Jeu de Windows quand vous jouez.",
      "Aktiviere den Windows-Spielmodus beim Spielen.",
      "شغّل وضع الألعاب في Windows عند اللعب."],
    ["Start Windows fresh after shutdown instead of reusing a saved session.",
      "Inicia Windows desde cero tras apagar el equipo, sin reutilizar una sesión guardada.",
      "Após o desligamento, inicie o Windows sem reutilizar uma sessão salva.",
      "Après un arrêt, redémarrez Windows sans réutiliser une session enregistrée.",
      "Starte Windows nach dem Herunterfahren neu, ohne eine gespeicherte Sitzung zu laden.",
      "ابدأ تشغيل Windows من جديد بعد إيقاف التشغيل دون إعادة استخدام جلسة محفوظة."],
    ["Use short, fixed slices of CPU time when Windows switches between tasks.",
      "Usa intervalos de CPU cortos y fijos al alternar entre tareas.",
      "Use intervalos curtos e fixos de CPU quando o Windows alternar entre tarefas.",
      "Utilisez de courts intervalles fixes de temps processeur entre les tâches.",
      "Nutze kurze, feste CPU-Zeitabschnitte beim Wechsel zwischen Aufgaben.",
      "استخدم فترات قصيرة وثابتة من وقت المعالج عند تنقّل Windows بين المهام."],
    ["Set the CPU share for lower-priority tasks to 10% during multimedia use.",
      "Reserva el 10 % de la CPU para tareas de menor prioridad durante la reproducción multimedia.",
      "Reserve 10% da CPU para tarefas de menor prioridade durante a reprodução de mídia.",
      "Réservez 10 % du processeur aux tâches moins prioritaires pendant la lecture multimédia.",
      "Reserviere bei der Medienwiedergabe 10 % der CPU für Aufgaben mit niedrigerer Priorität.",
      "خصّص 10٪ من وقت المعالج للمهام الأقل أولوية أثناء تشغيل الوسائط."],
    ["Ask Windows to queue at most one frame for display where supported.",
      "Pide a Windows que ponga como máximo un fotograma en cola cuando sea posible.",
      "Peça ao Windows que mantenha no máximo um quadro na fila de exibição quando houver suporte.",
      "Demandez à Windows de ne garder qu’une image en attente d’affichage si possible.",
      "Lass Windows nach Möglichkeit nur ein Bild für die Anzeige in der Warteschlange halten.",
      "اطلب من Windows إبقاء إطار واحد على الأكثر في قائمة انتظار العرض عند دعم ذلك."],
    ["Set the Windows storage driver’s delay limit to zero where supported.",
      "Establece en cero el límite de espera del controlador de almacenamiento si lo admite.",
      "Defina o limite de espera do driver de armazenamento como zero se houver suporte.",
      "Réglez le délai limite du pilote de stockage Windows sur zéro si cette option est prise en charge.",
      "Setze die Wartezeitgrenze des Windows-Speichertreibers auf null, sofern unterstützt.",
      "اضبط حد التأخير في برنامج تشغيل التخزين في Windows على صفر عند دعم ذلك."],
    ["Stop Windows from asking you to rate your experience.",
      "Evita que Windows te pida valorar tu experiencia.",
      "Impeça que o Windows peça para você avaliar sua experiência.",
      "Empêchez Windows de vous demander d’évaluer votre expérience.",
      "Verhindere, dass Windows dich um eine Bewertung bittet.",
      "امنع Windows من طلب تقييم تجربتك."],
    ["Keep your PC name out of Windows diagnostic reports.",
      "Excluye el nombre del equipo de los informes de diagnóstico de Windows.",
      "Oculte o nome do PC nos relatórios de diagnóstico do Windows.",
      "Excluez le nom de votre PC des rapports de diagnostic Windows.",
      "Lass den PC-Namen aus den Windows-Diagnoseberichten weg.",
      "استبعد اسم الكمبيوتر من تقارير تشخيص Windows."],
    ["Use the lowest diagnostic data level your Windows edition allows.",
      "Usa el nivel mínimo de datos de diagnóstico que permite tu edición de Windows.",
      "Use o nível mínimo de dados de diagnóstico permitido pela sua edição do Windows.",
      "Utilisez le niveau minimal de données de diagnostic autorisé par votre édition de Windows.",
      "Sende nur so viele Diagnosedaten, wie deine Windows-Edition mindestens verlangt.",
      "استخدم أدنى مستوى من بيانات التشخيص يسمح به إصدار Windows لديك."],
    ["Limit what Windows learns from your handwriting.",
      "Limita lo que Windows aprende de tu escritura a mano.",
      "Limite o que o Windows aprende com sua escrita à mão.",
      "Limitez ce que Windows apprend de votre écriture manuscrite.",
      "Begrenze, was Windows aus deiner Handschrift lernt.",
      "حدّ مما يتعلّمه Windows من كتابتك بخط اليد."],
    ["Limit what Windows learns from the words you type.",
      "Limita lo que Windows aprende de las palabras que escribes con el teclado.",
      "Limite o que o Windows aprende com as palavras que você digita.",
      "Limitez ce que Windows apprend des mots que vous tapez.",
      "Begrenze, was Windows aus deinen getippten Wörtern lernt.",
      "حدّ مما يتعلّمه Windows من الكلمات التي تكتبها بلوحة المفاتيح."],
    ["Stop Windows from adding contact names to your personal dictionary.",
      "Impide que Windows añada los nombres de tus contactos al diccionario personal.",
      "Impeça que o Windows adicione nomes de contatos ao seu dicionário pessoal.",
      "Empêchez Windows d’ajouter les noms de vos contacts à votre dictionnaire personnel.",
      "Verhindere, dass Windows Kontaktnamen in dein persönliches Wörterbuch aufnimmt.",
      "امنع Windows من إضافة أسماء جهات الاتصال إلى قاموسك الشخصي."],
    ["Turn off the Windows feed of recent app and document activity.",
      "Desactiva la lista de actividad reciente de aplicaciones y documentos en Windows.",
      "Desative o feed de atividades recentes de aplicativos e documentos no Windows.",
      "Désactivez le fil des activités récentes des applications et documents dans Windows.",
      "Schalte die Übersicht der letzten App- und Dokumentaktivitäten in Windows aus.",
      "أوقف موجز نشاط التطبيقات والمستندات الأخير في Windows."],
    ["Stop apps from adding new entries to Windows activity history.",
      "Impide que las aplicaciones añadan entradas al historial de actividad de Windows.",
      "Impeça que os aplicativos adicionem registros ao histórico de atividades do Windows.",
      "Empêchez les applications d’ajouter des entrées à l’historique des activités de Windows.",
      "Verhindere, dass Apps neue Einträge zum Windows-Aktivitätsverlauf hinzufügen.",
      "امنع التطبيقات من إضافة إدخالات جديدة إلى سجل نشاط Windows."],
    ["Stop Windows from uploading your activity history to Microsoft.",
      "Evita que Windows envíe tu historial de actividad a Microsoft.",
      "Impeça que o Windows envie seu histórico de atividades à Microsoft.",
      "Empêchez Windows d’envoyer votre historique des activités à Microsoft.",
      "Verhindere, dass Windows deinen Aktivitätsverlauf an Microsoft sendet.",
      "امنع Windows من رفع سجل نشاطك إلى Microsoft."],
    ["Prevent apps from using your Windows advertising ID to personalize ads.",
      "Impide que las aplicaciones usen tu identificador de publicidad de Windows para personalizar anuncios.",
      "Impeça que os aplicativos usem sua ID de publicidade do Windows para personalizar anúncios.",
      "Empêchez les applications de personnaliser les annonces avec votre identifiant publicitaire Windows.",
      "Verhindere, dass Apps deine Windows-Werbe-ID für personalisierte Werbung verwenden.",
      "امنع التطبيقات من استخدام معرّف الإعلانات في Windows لتخصيص الإعلانات."],
    ["Stop Windows from using diagnostic data to personalize tips and offers.",
      "Evita que Windows use datos de diagnóstico para personalizar consejos y ofertas.",
      "Impeça que o Windows use dados de diagnóstico para personalizar dicas e ofertas.",
      "Empêchez Windows de personnaliser les conseils et offres avec les données de diagnostic.",
      "Verhindere, dass Windows Diagnosedaten für persönliche Tipps und Angebote nutzt.",
      "امنع Windows من استخدام بيانات التشخيص لتخصيص النصائح والعروض."],
    ["Stop sharing writing samples with Microsoft to improve typing and pen input.",
      "Deja de enviar a Microsoft muestras de escritura para mejorar el uso del teclado y el lápiz.",
      "Pare de enviar à Microsoft amostras de escrita para aprimorar a digitação e o uso da caneta.",
      "Cessez d’envoyer à Microsoft des exemples d’écriture pour améliorer la saisie au clavier et au stylet.",
      "Sende keine Schreibproben zur Verbesserung der Tastatur- und Stifteingabe an Microsoft.",
      "أوقف مشاركة نماذج الكتابة مع Microsoft لتحسين الإدخال بلوحة المفاتيح والقلم."],
    ["Stop Windows from tracking app launches to personalize Start and Search.",
      "Impide que Windows registre las aplicaciones que abres para personalizar Inicio y Buscar.",
      "Impeça que o Windows registre os aplicativos abertos para personalizar o menu Iniciar e a Pesquisa.",
      "Empêchez Windows de suivre les lancements d’applications pour personnaliser Démarrer et Recherche.",
      "Verhindere, dass Windows App-Starts zur Anpassung von Startmenü und Suche erfasst.",
      "امنع Windows من تتبع تشغيل التطبيقات لتخصيص قائمة «ابدأ» والبحث."],
    ["Download updates directly and stop exchanging them with other PCs.",
      "Descarga las actualizaciones directamente y deja de intercambiarlas con otros equipos.",
      "Baixe atualizações diretamente e pare de compartilhá-las com outros PCs.",
      "Téléchargez directement les mises à jour et cessez de les échanger avec d’autres PC.",
      "Lade Updates direkt herunter und tausche sie nicht mehr mit anderen PCs aus.",
      "نزّل التحديثات مباشرة وأوقف تبادلها مع أجهزة الكمبيوتر الأخرى."],
    ["Turn off Microsoft app suggestions and promotions on supported editions.",
      "Desactiva las sugerencias de aplicaciones y las promociones de Microsoft en ediciones compatibles.",
      "Desative sugestões de aplicativos e promoções da Microsoft nas edições compatíveis.",
      "Désactivez les suggestions d’applications et les promotions Microsoft sur les éditions compatibles.",
      "Schalte App-Vorschläge und Werbung von Microsoft in unterstützten Editionen aus.",
      "أوقف اقتراحات التطبيقات وعروض Microsoft الترويجية في الإصدارات المدعومة."],
    ["Turn off Windows location access. Find My Device may stop working.",
      "Desactiva el acceso a la ubicación de Windows. Encontrar mi dispositivo podría dejar de funcionar.",
      "Desative o acesso à localização no Windows. Localizar meu dispositivo pode parar de funcionar.",
      "Désactivez la localisation Windows. La fonction Localiser mon appareil pourrait cesser de fonctionner.",
      "Schalte den Windows-Standortzugriff aus. „Mein Gerät suchen“ funktioniert dann eventuell nicht mehr.",
      "أوقف الوصول إلى الموقع في Windows. قد تتوقف ميزة «العثور على جهازي» عن العمل."],
    ["Turn off the Windows Widgets board, including news and weather.",
      "Desactiva el panel de Widgets de Windows, incluidas las noticias y el tiempo.",
      "Desative o painel de Widgets do Windows, incluindo notícias e previsão do tempo.",
      "Désactivez le panneau Widgets de Windows, y compris les actualités et la météo.",
      "Schalte das Windows-Widgetboard einschließlich Nachrichten und Wetter aus.",
      "أوقف لوحة عناصر واجهة المستخدم في Windows بما فيها الأخبار والطقس."],
    ["Hide the Widgets button on the taskbar while keeping Widgets installed.",
      "Oculta el botón de Widgets en la barra de tareas sin desinstalar los widgets.",
      "Oculte o botão de Widgets na barra de tarefas sem desinstalar os widgets.",
      "Masquez le bouton Widgets de la barre des tâches sans désinstaller les widgets.",
      "Blende die Widgets-Schaltfläche in der Taskleiste aus. Die Widgets bleiben installiert.",
      "أخفِ زر عناصر واجهة المستخدم من شريط المهام مع إبقائها مثبّتة."],
    ["Turn off animated transitions on the Windows taskbar.",
      "Desactiva las transiciones animadas en la barra de tareas de Windows.",
      "Desative as transições animadas da barra de tarefas do Windows.",
      "Désactivez les transitions animées dans la barre des tâches Windows.",
      "Schalte animierte Übergänge in der Windows-Taskleiste aus.",
      "أوقف تأثيرات الانتقال المتحركة في شريط مهام Windows."],
    ["Stop Brave from sending anonymous reports about which features you use.",
      "Evita que Brave envíe informes anónimos sobre las funciones que usas.",
      "Impeça que o Brave envie relatórios anônimos sobre os recursos que você usa.",
      "Empêchez Brave d’envoyer des rapports anonymes sur les fonctions que vous utilisez.",
      "Verhindere anonyme Brave-Berichte über die von dir genutzten Funktionen.",
      "امنع Brave من إرسال تقارير مجهولة الهوية عن الميزات التي تستخدمها."],
    ["Stop Brave from sending periodic browser usage reports.",
      "Evita que Brave envíe informes periódicos sobre el uso del navegador.",
      "Impeça que o Brave envie relatórios periódicos de uso do navegador.",
      "Empêchez Brave d’envoyer des rapports périodiques sur l’utilisation du navigateur.",
      "Verhindere, dass Brave regelmäßig Berichte zur Browsernutzung sendet.",
      "امنع Brave من إرسال تقارير دورية عن استخدام المتصفح."],
    ["Turn off AI writing tools in supported versions of Notepad.",
      "Desactiva las herramientas de escritura con IA en versiones compatibles del Bloc de notas.",
      "Desative as ferramentas de escrita com IA nas versões compatíveis do Bloco de Notas.",
      "Désactivez les outils de rédaction par IA dans les versions compatibles du Bloc-notes.",
      "Schalte KI-Schreibhilfen in unterstützten Versionen des Windows-Editors aus.",
      "أوقف أدوات الكتابة بالذكاء الاصطناعي في الإصدارات المدعومة من «المفكرة»."],
    ["Let Windows decide when to display video and apps on separate layers.",
      "Deja que Windows decida cuándo mostrar vídeos y aplicaciones en capas separadas.",
      "Deixe o Windows decidir quando exibir vídeos e aplicativos em camadas separadas.",
      "Laissez Windows décider quand afficher les vidéos et les applications sur des couches distinctes.",
      "Lass Windows entscheiden, wann Videos und Apps auf getrennten Ebenen angezeigt werden.",
      "دع Windows يقرر متى تظهر مقاطع الفيديو والتطبيقات في طبقات منفصلة."],
    ["Let Windows choose its default fullscreen mode for games.",
      "Deja que Windows elija su modo predeterminado de pantalla completa para juegos.",
      "Deixe o Windows escolher o modo padrão de tela cheia para jogos.",
      "Laissez Windows choisir son mode plein écran par défaut pour les jeux.",
      "Lass Windows den Standard-Vollbildmodus für Spiele auswählen.",
      "دع Windows يختَر وضع ملء الشاشة الافتراضي للألعاب."],
    ["Clear the custom rule for how Windows handles fullscreen games.",
      "Elimina la regla personalizada de Windows para los juegos en pantalla completa.",
      "Remova a regra personalizada do Windows para jogos em tela cheia.",
      "Supprimez la règle personnalisée de Windows pour les jeux en plein écran.",
      "Entferne die benutzerdefinierte Windows-Regel für Spiele im Vollbildmodus.",
      "احذف القاعدة المخصصة للتعامل مع ألعاب ملء الشاشة في Windows."],
    ["Reset how Windows handles your personal fullscreen preferences.",
      "Restablece cómo Windows gestiona tus preferencias de pantalla completa.",
      "Redefina como o Windows usa suas preferências de tela cheia.",
      "Réinitialisez la manière dont Windows applique vos préférences de plein écran.",
      "Setze zurück, wie Windows deine persönlichen Vollbildeinstellungen berücksichtigt.",
      "أعد ضبط كيفية تعامل Windows مع تفضيلاتك الشخصية لملء الشاشة."],
    ["Restore Windows defaults for fullscreen compatibility in DirectX games.",
      "Restablece la compatibilidad predeterminada de Windows con la pantalla completa en juegos DirectX.",
      "Restaure a compatibilidade padrão do Windows com tela cheia em jogos DirectX.",
      "Rétablissez les paramètres de compatibilité plein écran par défaut de Windows pour les jeux DirectX.",
      "Stelle die Windows-Standardwerte für die Vollbildkompatibilität von DirectX-Spielen wieder her.",
      "استعد إعدادات Windows الافتراضية لتوافق ملء الشاشة في ألعاب DirectX."],
    ["Clear custom fullscreen feature choices and use Windows defaults.",
      "Elimina los ajustes personalizados de pantalla completa y usa los predeterminados de Windows.",
      "Remova as opções personalizadas de tela cheia e use os padrões do Windows.",
      "Effacez vos options de plein écran et utilisez les paramètres par défaut de Windows.",
      "Lösche eigene Vollbildoptionen und verwende die Windows-Standardeinstellungen.",
      "أزل خيارات ملء الشاشة المخصصة واستخدم إعدادات Windows الافتراضية."],
    ["Choose a category or search. Open a status menu to apply or undo one change at a time.",
      "Elige una categoría o realiza una búsqueda. Abre el menú de estado para aplicar o deshacer un cambio a la vez.",
      "Escolha uma categoria ou pesquise. Abra o menu de status para aplicar ou desfazer uma alteração por vez.",
      "Choisissez une catégorie ou lancez une recherche. Ouvrez le menu d’état pour appliquer ou annuler une modification à la fois.",
      "Wähle eine Kategorie oder nutze die Suche. Über das Statusmenü kannst du einzelne Änderungen anwenden oder rückgängig machen.",
      "اختر فئة أو ابحث. افتح قائمة الحالة لتطبيق تغيير واحد أو التراجع عنه في كل مرة."],
    ["Restore original uses the values TaC9 saved on this PC.",
      "«Restaurar original» usa los valores que TaC9 guardó en este equipo.",
      "«Restaurar original» usa os valores que o TaC9 salvou neste PC.",
      "« Restaurer l’original » utilise les valeurs enregistrées par TaC9 sur ce PC.",
      "„Original wiederherstellen“ verwendet die von TaC9 auf diesem PC gespeicherten Werte.",
      "يستخدم خيار «استعادة الأصل» القيم التي حفظها TaC9 على هذا الكمبيوتر."],
    ["Restore original uses your saved setting. Delete tweak resets it to the Windows default.",
      "«Restaurar original» recupera el ajuste guardado. «Eliminar ajuste» vuelve al valor predeterminado de Windows.",
      "«Restaurar original» recupera a configuração salva. «Excluir ajuste» volta ao padrão do Windows.",
      "« Restaurer l’original » récupère votre réglage enregistré. « Supprimer le réglage » rétablit la valeur par défaut de Windows.",
      "„Original wiederherstellen“ lädt deine gespeicherte Einstellung. „Anpassung entfernen“ setzt sie auf den Windows-Standard zurück.",
      "يعيد «استعادة الأصل» إعدادك المحفوظ. يعيد «حذف التعديل» إعداد Windows الافتراضي."],
    ["Status & actions",
      "Estado y acciones",
      "Status e ações",
      "État et actions",
      "Status und Aktionen",
      "الحالة والإجراءات"],
    ["Original saved",
      "Original guardado",
      "Original salvo",
      "Original enregistré",
      "Original gespeichert",
      "حُفظ الإعداد الأصلي"]
  ];
  for (const [label, es, pt, fr, de, ar] of tweakEffectsCopy) {
    for (const [code, value] of Object.entries({ es, pt, fr, de, ar })) {
      if (catalogs[code] && !catalogs[code][label]) catalogs[code][label] = value;
    }
  }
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
