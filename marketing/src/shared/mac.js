/* Lumi marketing mockup builder — injects the macOS window into #app.
   Shared by every poster language; UI chrome strings live in PACKS. */

(function () {
  const PACKS = {
    en: {
      settingsWindow: "Settings",
      agentChat: "Agent Chat",
      you: "You",
      ready: "Ready",
      lineCol: (l, c) => `Line ${l}, Col ${c}`,
      explorer: "Explorer",
      search: "Search",
      conversations: "Conversations",
      userMsg: "Refactor the editor layout so the bottom panel stays attached to the active workspace.",
      agentMsg1: "I found the split layout and panel registration points. I will update the panel behavior and keep the plugin contributions intact.",
      agentMsg2: "Done. The panel now preserves height per workspace and keeps terminal tabs mounted during layout changes.",
      toolRead: "Read files",
      toolEdit: "Edit applied",
      toolEditDetail: "Updated bottom panel sizing",
      input1: "Ask Lumi to inspect, edit, or run tools",
      input2: "Explain the active selection and suggest tests",
      convs: [
        ["Refactor editor layout", "Modified 5 files"],
        ["Add database query view", "SQLite result table"],
        ["Fix terminal tab restore", "Session persistence"],
        ["Review plugin settings", "Remote model config"],
        ["Prepare release notes", "v1.4.0"],
      ],
      tabs: { terminal: "Terminal", problems: "Problems", search: "Search", symbols: "Symbols" },
      deviceInfo: "Device Info",
      liveSample: "Live sample",
      cpu: "CPU",
      memory: "Memory",
      network: "Network",
      diskIO: "Disk I/O",
      diskManager: "Disk Manager",
      free: (n) => `${n} GB free`,
      used: "used",
      largeFiles: "Large Files",
      items: (n) => `${n} items`,
      dirAnalysis: "Directory Analysis",
      scanning: "Scanning",
      systemCleanup: "System Cleanup",
      xcodeCleanup: "Xcode Cleanup",
      connections: "Connections",
      addConnection: "Add Connection",
      connected: "Connected",
      tables: "Tables",
      query: "Query",
      run: "Run",
      results: "Results",
      rows: (n) => `${n} rows`,
      navAbout: "About",
      navGeneral: "General",
      navEditor: "Editor",
      navShortcuts: "Keyboard Shortcuts",
      navLocalModels: "Local Models",
      navRemoteProviders: "Remote Providers",
      navPlugins: "Plugins",
      navTheme: "Theme",
      remoteProviders: "Remote Providers",
      chooseProvider: "Choose a cloud provider and set your default model.",
      cloudProviders: "Cloud LLM Providers",
      reasoning: "Reasoning models",
      apiKey: "API Key",
      availableModels: "Available Models",
      modelDesc55: "Best for complex coding and long-running work",
      modelDesc54: "Strong everyday coding model",
      modelDescMini: "Fast and cost-efficient",
      modelDescCodex: "Coding-optimized model",
      tools: "Tools",
      vision: "Vision",
      enabledPlugins: "Enabled Plugins",
      pluginNames: ["Editor", "Agent Chat", "Terminal", "Database", "Disk", "Device"],
    },

    hans: {
      settingsWindow: "设置",
      agentChat: "智能体对话",
      you: "你",
      ready: "就绪",
      lineCol: (l, c) => `行 ${l}，列 ${c}`,
      explorer: "资源管理器",
      search: "搜索",
      conversations: "会话",
      userMsg: "重构编辑器布局，让底部面板始终附着在当前工作区。",
      agentMsg1: "我找到了分栏布局和面板注册的位置。我会更新面板行为，并保留插件贡献的部分。",
      agentMsg2: "完成。面板现在会按工作区保留高度，并在布局变化时保持终端标签页不卸载。",
      toolRead: "读取文件",
      toolEdit: "已应用编辑",
      toolEditDetail: "更新了底部面板尺寸",
      input1: "让 Lumi 检查、编辑或运行工具",
      input2: "解释当前选区并建议测试",
      convs: [
        ["重构编辑器布局", "修改了 5 个文件"],
        ["添加数据库查询视图", "SQLite 结果表格"],
        ["修复终端标签页恢复", "会话持久化"],
        ["审查插件设置", "远程模型配置"],
        ["准备发布说明", "v1.4.0"],
      ],
      tabs: { terminal: "终端", problems: "问题", search: "搜索", symbols: "符号" },
      deviceInfo: "设备信息",
      liveSample: "实时采样",
      cpu: "CPU",
      memory: "内存",
      network: "网络",
      diskIO: "磁盘 I/O",
      diskManager: "磁盘管理",
      free: (n) => `${n} GB 可用`,
      used: "已用",
      largeFiles: "大文件",
      items: (n) => `${n} 项`,
      dirAnalysis: "目录分析",
      scanning: "扫描中",
      systemCleanup: "系统清理",
      xcodeCleanup: "Xcode 清理",
      connections: "连接",
      addConnection: "添加连接",
      connected: "已连接",
      tables: "数据表",
      query: "查询",
      run: "运行",
      results: "结果",
      rows: (n) => `${n} 行`,
      navAbout: "关于",
      navGeneral: "通用",
      navEditor: "编辑器",
      navShortcuts: "快捷键",
      navLocalModels: "本地模型",
      navRemoteProviders: "远程提供商",
      navPlugins: "插件",
      navTheme: "主题",
      remoteProviders: "远程提供商",
      chooseProvider: "选择一个云端提供商并设置默认模型。",
      cloudProviders: "云端 LLM 提供商",
      reasoning: "推理模型",
      apiKey: "API 密钥",
      availableModels: "可用模型",
      modelDesc55: "最适合复杂编程与长时间任务",
      modelDesc54: "稳定的日常编程模型",
      modelDescMini: "快速且经济",
      modelDescCodex: "编程优化的模型",
      tools: "工具",
      vision: "视觉",
      enabledPlugins: "已启用插件",
      pluginNames: ["编辑器", "智能体对话", "终端", "数据库", "磁盘", "设备"],
    },

    hant: {
      settingsWindow: "設定",
      agentChat: "智慧代理對話",
      you: "你",
      ready: "就緒",
      lineCol: (l, c) => `行 ${l}，欄 ${c}`,
      explorer: "檔案總管",
      search: "搜尋",
      conversations: "對話",
      userMsg: "重構編輯器版面，讓底部面板始終附著在目前的工作區。",
      agentMsg1: "我找到了分割版面和面板註冊的位置。我會更新面板行為，並保留外掛貢獻的部分。",
      agentMsg2: "完成。面板現在會依工作區保留高度，並在版面變化時保持終端機分頁不卸載。",
      toolRead: "讀取檔案",
      toolEdit: "已套用編輯",
      toolEditDetail: "更新了底部面板尺寸",
      input1: "請 Lumi 檢查、編輯或執行工具",
      input2: "解釋目前的選取範圍並建議測試",
      convs: [
        ["重構編輯器版面", "修改了 5 個檔案"],
        ["新增資料庫查詢檢視", "SQLite 結果表格"],
        ["修正終端機分頁還原", "工作階段持續化"],
        ["檢視外掛設定", "遠端模型設定"],
        ["準備發行說明", "v1.4.0"],
      ],
      tabs: { terminal: "終端機", problems: "問題", search: "搜尋", symbols: "符號" },
      deviceInfo: "裝置資訊",
      liveSample: "即時取樣",
      cpu: "CPU",
      memory: "記憶體",
      network: "網路",
      diskIO: "磁碟 I/O",
      diskManager: "磁碟管理",
      free: (n) => `${n} GB 可用`,
      used: "已用",
      largeFiles: "大型檔案",
      items: (n) => `${n} 項`,
      dirAnalysis: "目錄分析",
      scanning: "掃描中",
      systemCleanup: "系統清理",
      xcodeCleanup: "Xcode 清理",
      connections: "連線",
      addConnection: "新增連線",
      connected: "已連線",
      tables: "資料表",
      query: "查詢",
      run: "執行",
      results: "結果",
      rows: (n) => `${n} 列`,
      navAbout: "關於",
      navGeneral: "一般",
      navEditor: "編輯器",
      navShortcuts: "快速鍵",
      navLocalModels: "本機模型",
      navRemoteProviders: "遠端供應商",
      navPlugins: "外掛",
      navTheme: "主題",
      remoteProviders: "遠端供應商",
      chooseProvider: "選擇雲端供應商並設定預設模型。",
      cloudProviders: "雲端 LLM 供應商",
      reasoning: "推理模型",
      apiKey: "API 金鑰",
      availableModels: "可用模型",
      modelDesc55: "適合複雜程式設計與長時間任務",
      modelDesc54: "穩定的日常程式設計模型",
      modelDescMini: "快速且經濟",
      modelDescCodex: "針對程式設計最佳化",
      tools: "工具",
      vision: "視覺",
      enabledPlugins: "已啟用外掛",
      pluginNames: ["編輯器", "智慧代理對話", "終端機", "資料庫", "磁碟", "裝置"],
    },

    ja: {
      settingsWindow: "設定",
      agentChat: "エージェントチャット",
      you: "あなた",
      ready: "準備完了",
      lineCol: (l, c) => `行 ${l}、列 ${c}`,
      explorer: "エクスプローラー",
      search: "検索",
      conversations: "会話",
      userMsg: "エディターレイアウトをリファクタリングし、ボトムパネルが常にアクティブなワークスペースに固定されるようにする。",
      agentMsg1: "分割レイアウトとパネル登録箇所を見つけました。パネルの挙動を更新し、プラグインの提供部分は維持します。",
      agentMsg2: "完了しました。パネルはワークスペースごとに高さを保持し、レイアウト変更中もターミナルタブを維持します。",
      toolRead: "ファイルを読み取り",
      toolEdit: "編集を適用",
      toolEditDetail: "ボトムパネルのサイズを更新",
      input1: "Lumi に検査・編集・ツール実行を依頼",
      input2: "選択範囲を説明し、テストを提案する",
      convs: [
        ["エディターレイアウトをリファクタリング", "5 ファイルを変更"],
        ["データベースのクエリビューを追加", "SQLite 結果テーブル"],
        ["ターミナルタブの復元を修正", "セッションの永続化"],
        ["プラグイン設定を確認", "リモートモデルの構成"],
        ["リリースノートを準備", "v1.4.0"],
      ],
      tabs: { terminal: "ターミナル", problems: "問題", search: "検索", symbols: "シンボル" },
      deviceInfo: "デバイス情報",
      liveSample: "ライブサンプル",
      cpu: "CPU",
      memory: "メモリ",
      network: "ネットワーク",
      diskIO: "ディスク I/O",
      diskManager: "ディスクマネージャー",
      free: (n) => `${n} GB 空き`,
      used: "使用中",
      largeFiles: "大きいファイル",
      items: (n) => `${n} 項目`,
      dirAnalysis: "ディレクトリ分析",
      scanning: "スキャン中",
      systemCleanup: "システムクリーンアップ",
      xcodeCleanup: "Xcode クリーンアップ",
      connections: "接続",
      addConnection: "接続を追加",
      connected: "接続済み",
      tables: "テーブル",
      query: "クエリ",
      run: "実行",
      results: "結果",
      rows: (n) => `${n} 行`,
      navAbout: "このアプリについて",
      navGeneral: "一般",
      navEditor: "エディター",
      navShortcuts: "キーボードショートカット",
      navLocalModels: "ローカルモデル",
      navRemoteProviders: "リモートプロバイダ",
      navPlugins: "プラグイン",
      navTheme: "テーマ",
      remoteProviders: "リモートプロバイダ",
      chooseProvider: "クラウドプロバイダを選択し、デフォルトモデルを設定します。",
      cloudProviders: "クラウド LLM プロバイダ",
      reasoning: "推論モデル",
      apiKey: "API キー",
      availableModels: "利用可能なモデル",
      modelDesc55: "複雑なコーディングや長時間の作業に最適",
      modelDesc54: "日常のコーディングに適したモデル",
      modelDescMini: "高速で低コスト",
      modelDescCodex: "コーディングに最適化されたモデル",
      tools: "ツール",
      vision: "ビジョン",
      enabledPlugins: "有効なプラグイン",
      pluginNames: ["エディター", "エージェントチャット", "ターミナル", "データベース", "ディスク", "デバイス"],
    },

    es: {
      settingsWindow: "Ajustes",
      agentChat: "Chat del agente",
      you: "Tú",
      ready: "Listo",
      lineCol: (l, c) => `Línea ${l}, col. ${c}`,
      explorer: "Explorador",
      search: "Buscar",
      conversations: "Conversaciones",
      userMsg: "Reorganiza el diseño del editor para que el panel inferior permanezca unido al espacio de trabajo activo.",
      agentMsg1: "Encontré la vista dividida y los puntos de registro del panel. Actualizaré el comportamiento del panel y mantendré las aportaciones de los plugins.",
      agentMsg2: "Listo. El panel ahora conserva la altura por espacio de trabajo y mantiene las pestañas de terminal montadas durante los cambios de diseño.",
      toolRead: "Leer archivos",
      toolEdit: "Edición aplicada",
      toolEditDetail: "Tamaño del panel inferior actualizado",
      input1: "Pide a Lumi que inspeccione, edite o ejecute herramientas",
      input2: "Explica la selección activa y sugiere pruebas",
      convs: [
        ["Reorganizar diseño del editor", "5 archivos modificados"],
        ["Añadir vista de consultas", "Tabla de resultados SQLite"],
        ["Corregir restauración de terminal", "Persistencia de sesión"],
        ["Revisar ajustes de plugins", "Configuración de modelos remotos"],
        ["Preparar notas de versión", "v1.4.0"],
      ],
      tabs: { terminal: "Terminal", problems: "Problemas", search: "Buscar", symbols: "Símbolos" },
      deviceInfo: "Información del dispositivo",
      liveSample: "Muestra en vivo",
      cpu: "CPU",
      memory: "Memoria",
      network: "Red",
      diskIO: "E/S de disco",
      diskManager: "Gestor de disco",
      free: (n) => `${n} GB libres`,
      used: "usado",
      largeFiles: "Archivos grandes",
      items: (n) => `${n} elementos`,
      dirAnalysis: "Análisis de directorios",
      scanning: "Analizando",
      systemCleanup: "Limpieza del sistema",
      xcodeCleanup: "Limpieza de Xcode",
      connections: "Conexiones",
      addConnection: "Añadir conexión",
      connected: "Conectado",
      tables: "Tablas",
      query: "Consulta",
      run: "Ejecutar",
      results: "Resultados",
      rows: (n) => `${n} filas`,
      navAbout: "Acerca de",
      navGeneral: "General",
      navEditor: "Editor",
      navShortcuts: "Atajos de teclado",
      navLocalModels: "Modelos locales",
      navRemoteProviders: "Proveedores remotos",
      navPlugins: "Plugins",
      navTheme: "Tema",
      remoteProviders: "Proveedores remotos",
      chooseProvider: "Elige un proveedor en la nube y define tu modelo predeterminado.",
      cloudProviders: "Proveedores LLM en la nube",
      reasoning: "Modelos de razonamiento",
      apiKey: "Clave de API",
      availableModels: "Modelos disponibles",
      modelDesc55: "Ideal para programación compleja y tareas largas",
      modelDesc54: "Buen modelo para el día a día",
      modelDescMini: "Rápido y económico",
      modelDescCodex: "Modelo optimizado para programar",
      tools: "Herramientas",
      vision: "Visión",
      enabledPlugins: "Plugins activados",
      pluginNames: ["Editor", "Chat del agente", "Terminal", "Base de datos", "Disco", "Dispositivo"],
    },

    de: {
      settingsWindow: "Einstellungen",
      agentChat: "Agent-Chat",
      you: "Du",
      ready: "Bereit",
      lineCol: (l, c) => `Zeile ${l}, Spalte ${c}`,
      explorer: "Explorer",
      search: "Suchen",
      conversations: "Unterhaltungen",
      userMsg: "Refaktoriere das Editor-Layout, sodass das untere Panel am aktiven Arbeitsbereich bleibt.",
      agentMsg1: "Ich habe das geteilte Layout und die Panel-Registrierung gefunden. Ich passe das Panel-Verhalten an und behalte die Plugin-Beiträge bei.",
      agentMsg2: "Fertig. Das Panel behält jetzt die Höhe pro Arbeitsbereich und hält Terminal-Tabs bei Layoutänderungen eingebunden.",
      toolRead: "Dateien lesen",
      toolEdit: "Änderung angewendet",
      toolEditDetail: "Größe des unteren Panels aktualisiert",
      input1: "Bitte Lumi, zu prüfen, zu bearbeiten oder Tools auszuführen",
      input2: "Erkläre die aktive Auswahl und schlage Tests vor",
      convs: [
        ["Editor-Layout refaktorieren", "5 Dateien geändert"],
        ["Datenbank-Ansicht hinzufügen", "SQLite-Ergebnistabelle"],
        ["Terminal-Wiederherstellung beheben", "Sitzungspersistenz"],
        ["Plugin-Einstellungen prüfen", "Remote-Modellkonfiguration"],
        ["Release-Notes vorbereiten", "v1.4.0"],
      ],
      tabs: { terminal: "Terminal", problems: "Probleme", search: "Suchen", symbols: "Symbole" },
      deviceInfo: "Geräteinfos",
      liveSample: "Live-Beispiel",
      cpu: "CPU",
      memory: "Arbeitsspeicher",
      network: "Netzwerk",
      diskIO: "Datenträger-E/A",
      diskManager: "Datenträgerverwaltung",
      free: (n) => `${n} GB frei`,
      used: "belegt",
      largeFiles: "Große Dateien",
      items: (n) => `${n} Elemente`,
      dirAnalysis: "Verzeichnisanalyse",
      scanning: "Analyse läuft",
      systemCleanup: "Systembereinigung",
      xcodeCleanup: "Xcode-Bereinigung",
      connections: "Verbindungen",
      addConnection: "Verbindung hinzufügen",
      connected: "Verbunden",
      tables: "Tabellen",
      query: "Abfrage",
      run: "Ausführen",
      results: "Ergebnisse",
      rows: (n) => `${n} Zeilen`,
      navAbout: "Info",
      navGeneral: "Allgemein",
      navEditor: "Editor",
      navShortcuts: "Tastenkürzel",
      navLocalModels: "Lokale Modelle",
      navRemoteProviders: "Remote-Anbieter",
      navPlugins: "Plugins",
      navTheme: "Design",
      remoteProviders: "Remote-Anbieter",
      chooseProvider: "Wähle einen Cloud-Anbieter und lege dein Standardmodell fest.",
      cloudProviders: "Cloud-LLM-Anbieter",
      reasoning: "Reasoning-Modelle",
      apiKey: "API-Schlüssel",
      availableModels: "Verfügbare Modelle",
      modelDesc55: "Ideal für komplexes Programmieren und lange Aufgaben",
      modelDesc54: "Solides Modell für den Alltag",
      modelDescMini: "Schnell und kosteneffizient",
      modelDescCodex: "Auf Programmieren optimiert",
      tools: "Tools",
      vision: "Vision",
      enabledPlugins: "Aktivierte Plugins",
      pluginNames: ["Editor", "Agent-Chat", "Terminal", "Datenbank", "Datenträger", "Gerät"],
    },

    fr: {
      settingsWindow: "Réglages",
      agentChat: "Chat agent",
      you: "Vous",
      ready: "Prêt",
      lineCol: (l, c) => `Ligne ${l}, col. ${c}`,
      explorer: "Explorateur",
      search: "Rechercher",
      conversations: "Conversations",
      userMsg: "Refactorise la mise en page de l'éditeur pour que le panneau inférieur reste attaché à l'espace de travail actif.",
      agentMsg1: "J'ai trouvé la vue scindée et les points d'enregistrement du panneau. Je vais adapter le comportement du panneau tout en conservant les contributions des plugins.",
      agentMsg2: "Terminé. Le panneau conserve désormais sa hauteur par espace de travail et garde les onglets de terminal montés pendant les changements de mise en page.",
      toolRead: "Lire les fichiers",
      toolEdit: "Modification appliquée",
      toolEditDetail: "Taille du panneau inférieur mise à jour",
      input1: "Demandez à Lumi d'inspecter, modifier ou exécuter des outils",
      input2: "Expliquer la sélection active et proposer des tests",
      convs: [
        ["Refactoriser la mise en page", "5 fichiers modifiés"],
        ["Ajouter la vue de requêtes", "Table de résultats SQLite"],
        ["Corriger la restauration du terminal", "Persistance de session"],
        ["Vérifier les réglages des plugins", "Configuration des modèles distants"],
        ["Préparer les notes de version", "v1.4.0"],
      ],
      tabs: { terminal: "Terminal", problems: "Problèmes", search: "Rechercher", symbols: "Symboles" },
      deviceInfo: "Informations sur l'appareil",
      liveSample: "Aperçu en direct",
      cpu: "CPU",
      memory: "Mémoire",
      network: "Réseau",
      diskIO: "E/S disque",
      diskManager: "Gestionnaire de disque",
      free: (n) => `${n} Go libres`,
      used: "utilisé",
      largeFiles: "Fichiers volumineux",
      items: (n) => `${n} éléments`,
      dirAnalysis: "Analyse des dossiers",
      scanning: "Analyse en cours",
      systemCleanup: "Nettoyage du système",
      xcodeCleanup: "Nettoyage Xcode",
      connections: "Connexions",
      addConnection: "Ajouter une connexion",
      connected: "Connecté",
      tables: "Tables",
      query: "Requête",
      run: "Exécuter",
      results: "Résultats",
      rows: (n) => `${n} lignes`,
      navAbout: "À propos",
      navGeneral: "Général",
      navEditor: "Éditeur",
      navShortcuts: "Raccourcis clavier",
      navLocalModels: "Modèles locaux",
      navRemoteProviders: "Fournisseurs distants",
      navPlugins: "Plugins",
      navTheme: "Thème",
      remoteProviders: "Fournisseurs distants",
      chooseProvider: "Choisissez un fournisseur cloud et définissez votre modèle par défaut.",
      cloudProviders: "Fournisseurs LLM cloud",
      reasoning: "Modèles de raisonnement",
      apiKey: "Clé API",
      availableModels: "Modèles disponibles",
      modelDesc55: "Idéal pour le code complexe et les tâches longues",
      modelDesc54: "Bon modèle pour le quotidien",
      modelDescMini: "Rapide et économique",
      modelDescCodex: "Optimisé pour le code",
      tools: "Outils",
      vision: "Vision",
      enabledPlugins: "Plugins activés",
      pluginNames: ["Éditeur", "Chat agent", "Terminal", "Base de données", "Disque", "Appareil"],
    },

    pt: {
      settingsWindow: "Ajustes",
      agentChat: "Chat do agente",
      you: "Você",
      ready: "Pronto",
      lineCol: (l, c) => `Linha ${l}, col. ${c}`,
      explorer: "Explorador",
      search: "Pesquisar",
      conversations: "Conversas",
      userMsg: "Reorganize o layout do editor para que o painel inferior fique sempre preso ao espaço de trabalho ativo.",
      agentMsg1: "Encontrei a divisão do layout e os pontos de registro do painel. Vou atualizar o comportamento do painel e manter as contribuições dos plugins.",
      agentMsg2: "Concluído. O painel agora mantém a altura por espaço de trabalho e conserva as abas do terminal montadas durante mudanças de layout.",
      toolRead: "Ler arquivos",
      toolEdit: "Edição aplicada",
      toolEditDetail: "Tamanho do painel inferior atualizado",
      input1: "Peça ao Lumi para inspecionar, editar ou executar ferramentas",
      input2: "Explique a seleção ativa e sugira testes",
      convs: [
        ["Reorganizar layout do editor", "5 arquivos modificados"],
        ["Adicionar visualização de consultas", "Tabela de resultados SQLite"],
        ["Corrigir restauração do terminal", "Persistência de sessão"],
        ["Revisar ajustes dos plugins", "Configuração de modelos remotos"],
        ["Preparar notas da versão", "v1.4.0"],
      ],
      tabs: { terminal: "Terminal", problems: "Problemas", search: "Pesquisar", symbols: "Símbolos" },
      deviceInfo: "Informações do dispositivo",
      liveSample: "Amostra ao vivo",
      cpu: "CPU",
      memory: "Memória",
      network: "Rede",
      diskIO: "E/S de disco",
      diskManager: "Gerenciador de disco",
      free: (n) => `${n} GB livres`,
      used: "usado",
      largeFiles: "Arquivos grandes",
      items: (n) => `${n} itens`,
      dirAnalysis: "Análise de diretórios",
      scanning: "Analisando",
      systemCleanup: "Limpeza do sistema",
      xcodeCleanup: "Limpeza do Xcode",
      connections: "Conexões",
      addConnection: "Adicionar conexão",
      connected: "Conectado",
      tables: "Tabelas",
      query: "Consulta",
      run: "Executar",
      results: "Resultados",
      rows: (n) => `${n} linhas`,
      navAbout: "Sobre",
      navGeneral: "Geral",
      navEditor: "Editor",
      navShortcuts: "Atalhos de teclado",
      navLocalModels: "Modelos locais",
      navRemoteProviders: "Provedores remotos",
      navPlugins: "Plugins",
      navTheme: "Tema",
      remoteProviders: "Provedores remotos",
      chooseProvider: "Escolha um provedor na nuvem e defina seu modelo padrão.",
      cloudProviders: "Provedores de LLM na nuvem",
      reasoning: "Modelos de raciocínio",
      apiKey: "Chave de API",
      availableModels: "Modelos disponíveis",
      modelDesc55: "Ideal para código complexo e tarefas longas",
      modelDesc54: "Bom modelo para o dia a dia",
      modelDescMini: "Rápido e econômico",
      modelDescCodex: "Otimizado para programação",
      tools: "Ferramentas",
      vision: "Visão",
      enabledPlugins: "Plugins ativados",
      pluginNames: ["Editor", "Chat do agente", "Terminal", "Banco de dados", "Disco", "Dispositivo"],
    },

    ko: {
      settingsWindow: "설정",
      agentChat: "에이전트 채팅",
      you: "나",
      ready: "준비됨",
      lineCol: (l, c) => `${l}행, ${c}열`,
      explorer: "탐색기",
      search: "검색",
      conversations: "대화",
      userMsg: "하단 패널이 항상 활성 워크스페이스에 붙어 있도록 편집기 레이아웃을 리팩터링하세요.",
      agentMsg1: "분할 레이아웃과 패널 등록 지점을 찾았습니다. 패널 동작을 업데이트하고 플러그인 기여는 그대로 유지하겠습니다.",
      agentMsg2: "완료했습니다. 이제 패널은 워크스페이스별로 높이를 유지하고 레이아웃이 바뀌어도 터미널 탭을 유지합니다.",
      toolRead: "파일 읽기",
      toolEdit: "편집 적용됨",
      toolEditDetail: "하단 패널 크기 업데이트됨",
      input1: "Lumi에게 검사, 편집 또는 도구 실행 요청",
      input2: "활성 선택 영역 설명 및 테스트 제안",
      convs: [
        ["편집기 레이아웃 리팩터링", "파일 5개 수정"],
        ["데이터베이스 쿼리 뷰 추가", "SQLite 결과 표"],
        ["터미널 탭 복원 수정", "세션 지속성"],
        ["플러그인 설정 검토", "원격 모델 구성"],
        ["릴리스 노트 준비", "v1.4.0"],
      ],
      tabs: { terminal: "터미널", problems: "문제", search: "검색", symbols: "심볼" },
      deviceInfo: "기기 정보",
      liveSample: "실시간 샘플",
      cpu: "CPU",
      memory: "메모리",
      network: "네트워크",
      diskIO: "디스크 I/O",
      diskManager: "디스크 관리자",
      free: (n) => `${n} GB 사용 가능`,
      used: "사용 중",
      largeFiles: "큰 파일",
      items: (n) => `${n}개 항목`,
      dirAnalysis: "디렉터리 분석",
      scanning: "스캔 중",
      systemCleanup: "시스템 정리",
      xcodeCleanup: "Xcode 정리",
      connections: "연결",
      addConnection: "연결 추가",
      connected: "연결됨",
      tables: "테이블",
      query: "쿼리",
      run: "실행",
      results: "결과",
      rows: (n) => `${n}개 행`,
      navAbout: "정보",
      navGeneral: "일반",
      navEditor: "편집기",
      navShortcuts: "키보드 단축키",
      navLocalModels: "로컬 모델",
      navRemoteProviders: "원격 제공자",
      navPlugins: "플러그인",
      navTheme: "테마",
      remoteProviders: "원격 제공자",
      chooseProvider: "클라우드 제공자를 선택하고 기본 모델을 설정하세요.",
      cloudProviders: "클라우드 LLM 제공자",
      reasoning: "추론 모델",
      apiKey: "API 키",
      availableModels: "사용 가능한 모델",
      modelDesc55: "복잡한 코딩과 장시간 작업에 최적",
      modelDesc54: "일상적인 코딩에 적합한 모델",
      modelDescMini: "빠르고 경제적",
      modelDescCodex: "코딩에 최적화된 모델",
      tools: "도구",
      vision: "비전",
      enabledPlugins: "활성화된 플러그인",
      pluginNames: ["편집기", "에이전트 채팅", "터미널", "데이터베이스", "디스크", "기기"],
    },
  };

  /* ===================== Icons ===================== */

  const I = {
    code: '<polyline points="16 18 22 12 16 6"/><polyline points="8 6 2 12 8 18"/>',
    prompt: '<polyline points="4 17 10 11 4 5"/><line x1="12" y1="19" x2="20" y2="19"/>',
    database: '<rect x="2" y="2" width="20" height="8" rx="2"/><rect x="2" y="14" width="20" height="8" rx="2"/><line x1="6" y1="6" x2="6.01" y2="6"/><line x1="6" y1="18" x2="6.01" y2="18"/>',
    explorer: '<rect x="2" y="4" width="20" height="16" rx="2"/><line x1="6" y1="8" x2="6.01" y2="8"/><line x1="10" y1="8" x2="18" y2="8"/><line x1="6" y1="12" x2="6.01" y2="12"/><line x1="10" y1="12" x2="18" y2="12"/><line x1="6" y1="16" x2="6.01" y2="16"/><line x1="10" y1="16" x2="18" y2="16"/>',
    device: '<rect x="2" y="3" width="20" height="14" rx="2"/><line x1="8" y1="21" x2="16" y2="21"/><line x1="12" y1="17" x2="12" y2="21"/>',
    chat: '<path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/>',
    gear: '<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06A1.65 1.65 0 0 0 4.68 15a1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06A1.65 1.65 0 0 0 9 4.68a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06A1.65 1.65 0 0 0 19.4 9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/>',
    folder: '<path d="M22 19a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h5l2 3h9a2 2 0 0 1 2 2z"/>',
    swift: '<path d="M12 2L2 7l10 5 10-5-10-5zM2 17l10 5 10-5M2 12l10 5 10-5"/>',
    doc: '<path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><polyline points="14 2 14 8 20 8"/>',
    search: '<circle cx="11" cy="11" r="8"/><line x1="21" y1="21" x2="16.65" y2="16.65"/>',
    plus: '<line x1="12" y1="5" x2="12" y2="19"/><line x1="5" y1="12" x2="19" y2="12"/>',
    layers: '<path d="M12 2L2 7l10 5 10-5-10-5z"/><path d="M2 17l10 5 10-5"/><path d="M2 12l10 5 10-5"/>',
    branch: '<circle cx="18" cy="18" r="3"/><circle cx="6" cy="12" r="3"/><path d="M18 9a9 9 0 0 0-9 9"/>',
    check: '<path d="M22 11.08V12a10 10 0 1 1-5.93-9.14"/><polyline points="22 4 12 14.01 9 11.01"/>',
    terminal: '<polyline points="4 17 10 11 4 5"/><line x1="12" y1="19" x2="20" y2="19"/>',
    warning: '<path d="M10.29 3.86L1.82 18a2 2 0 0 0 1.71 3h16.94a2 2 0 0 0 1.71-3L13.71 3.86a2 2 0 0 0-3.42 0z"/><line x1="12" y1="9" x2="12" y2="13"/><line x1="12" y1="17" x2="12.01" y2="17"/>',
    symbols: '<path d="M4 7V4h16v3"/><path d="M9 20h6"/><path d="M12 4v16"/>',
    cpu: '<rect x="4" y="4" width="16" height="16" rx="2"/><rect x="9" y="9" width="6" height="6"/><line x1="9" y1="1" x2="9" y2="4"/><line x1="15" y1="1" x2="15" y2="4"/><line x1="9" y1="20" x2="9" y2="23"/><line x1="15" y1="20" x2="15" y2="23"/><line x1="20" y1="9" x2="23" y2="9"/><line x1="20" y1="14" x2="23" y2="14"/><line x1="1" y1="9" x2="4" y2="9"/><line x1="1" y1="14" x2="4" y2="14"/>',
    memory: '<path d="M6 19v1a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v1"/><rect x="6" y="6" width="16" height="14" rx="2"/>',
    wifi: '<path d="M5 12.55a11 11 0 0 1 14.08 0"/><path d="M1.42 9a16 16 0 0 1 21.16 0"/><path d="M8.53 16.11a6 6 0 0 1 6.95 0"/><line x1="12" y1="20" x2="12.01" y2="20"/>',
    disk: '<line x1="22" y1="12" x2="2" y2="12"/><path d="M5.45 5.11L2 12v6a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-6l-3.45-6.89A2 2 0 0 0 16.76 4H7.24a2 2 0 0 0-1.79 1.11z"/>',
    file: '<path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><polyline points="14 2 14 8 20 8"/>',
    wrench: '<path d="M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94l-3.76 3.76z"/>',
    table: '<rect x="3" y="3" width="18" height="18" rx="2"/><line x1="3" y1="9" x2="21" y2="9"/><line x1="3" y1="15" x2="21" y2="15"/><line x1="9" y1="3" x2="9" y2="21"/>',
    play: '<polygon points="5 3 19 12 5 21 5 3"/>',
    attach: '<path d="M21.44 11.05l-9.19 9.19a6 6 0 0 1-8.49-8.49l9.19-9.19a4 4 0 0 1 5.66 5.66l-9.2 9.19a2 2 0 0 1-2.83-2.83l8.49-8.48"/>',
    send: '<path d="M12 19V5M5 12l7-7 7 7"/>',
    info: '<circle cx="12" cy="12" r="10"/><line x1="12" y1="16" x2="12" y2="12"/><line x1="12" y1="8" x2="12.01" y2="8"/>',
    cloud: '<path d="M18 10h-1.26A8 8 0 1 0 9 20h9a5 5 0 0 0 0-10z"/>',
    keyboard: '<rect x="2" y="6" width="20" height="12" rx="2"/><line x1="6" y1="10" x2="6.01" y2="10"/><line x1="10" y1="10" x2="10.01" y2="10"/><line x1="14" y1="10" x2="14.01" y2="10"/><line x1="18" y1="10" x2="18.01" y2="10"/><line x1="8" y1="14" x2="16" y2="14"/>',
    palette: '<circle cx="13.5" cy="6.5" r="2.5"/><path d="M17.5 10.5a2.5 2.5 0 1 0-2-1"/><path d="M6 18.5a2.5 2.5 0 1 0 1.8-.8"/><path d="M12 12.5a2.5 2.5 0 1 0 2-.8"/>',
    key: '<path d="M21 2l-2 2m-7.61 7.61a5.5 5.5 0 1 1-7.778 7.778 5.5 5.5 0 0 1 7.777-7.777zm0 0L15.5 7.5m0 0l3 3L22 7l-3-3m-3.5 3.5L19 4"/>',
    lock: '<rect x="3" y="11" width="18" height="11" rx="2" ry="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/>',
    circle: '<circle cx="12" cy="12" r="10"/>',
    sidebar: '<rect x="3" y="3" width="18" height="18" rx="2"/><path d="M15 3v18"/>',
  };

  const ico = (name, extra) => `<svg viewBox="0 0 24 24"${extra || ""}>${I[name]}</svg>`;

  /* ===================== Shared chrome ===================== */

  function frame(title, body, status) {
    return (
      `<div class="window-titlebar">
        <span class="traffic-light tl-red"></span>
        <span class="traffic-light tl-orange"></span>
        <span class="traffic-light tl-green"></span>
        <span class="window-title">${title}</span>
        <span class="window-trailing">${ico("sidebar", ' width="13" height="13" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"')}</span>
      </div>
      <div class="window-body flex-row flex-1">${body}</div>
      ${status || ""}`
    );
  }

  function statusBar(p) {
    return `<div class="status-bar">
      ${ico("branch")}
      <span>main</span>
      <span>LumiApp/Core/Views</span>
      <span class="spacer"></span>
      <span>Swift</span>
      <span>${p.lineCol(42, 18)}</span>
      ${ico("check")}
      <span>${p.ready}</span>
    </div>`;
  }

  function activityBar(selected) {
    const icons = ["code", "prompt", "database", "explorer", "device", "chat"];
    const items = icons
      .map((n, i) => `<div class="ab-item${i === selected ? " selected" : ""}">${ico(n)}</div>`)
      .join("");
    return `<div class="activity-bar">${items}<div class="ab-spacer"></div><div class="ab-bottom">${ico("gear")}</div></div>`;
  }

  function agentSidebar(p, placeholder, focused) {
    const tool = (icon, title, detail) => `<div class="tool-card">
      <div class="tool-icon">${ico(icon)}</div>
      <div class="tool-info"><div class="tool-title">${title}</div><div class="tool-detail">${detail}</div></div>
      <span class="tool-check">✓</span>
    </div>`;
    return `<div class="agent-sidebar">
      <div class="agent-header">
        <span style="display:flex;align-items:center;gap:6px">${ico("chat")} ${p.agentChat}</span>
        <span class="plus">${ico("plus")}</span>
      </div>
      <div class="agent-messages">
        <div class="msg user"><div class="role">${p.you}</div>${p.userMsg}</div>
        <div class="msg agent"><div class="role">Lumi</div>${p.agentMsg1}</div>
        ${tool("search", p.toolRead, "ContentView.swift, PanelContentView.swift")}
        ${tool("wrench", p.toolEdit, p.toolEditDetail)}
        <div class="msg agent"><div class="role">Lumi</div>${p.agentMsg2}</div>
      </div>
      <div class="agent-input-area">
        <div class="agent-input-box${focused ? " focused" : ""}">${placeholder}</div>
        <div class="agent-input-bar">
          ${ico("attach")}
          ${ico("layers")}
          <span>GPT-5.5</span>
          <div class="send-btn">${ico("send", ' fill="#fff" stroke="none"')}</div>
        </div>
      </div>
    </div>`;
  }

  /* ===================== Static editor content ===================== */

  const CODE_LINES = [
    ["cl-t", "struct ContentView: View {"],
    ["cl-b", "    @EnvironmentObject var pluginProvider: AppPluginVM"],
    ["cl-b", "    @EnvironmentObject var themeVM: AppThemeVM"],
    ["cl-t", " "],
    ["cl-t", "    var body: some View {"],
    ["cl-p", "        HSplitView {"],
    ["cl-g", "            ActivityBar()"],
    ["cl-g", "            RailView()"],
    ["cl-g", "            PanelContentView()"],
    ["cl-g", "            RightSidebarContainerView()"],
    ["cl-p", "        }"],
    ["cl-o", "        .background(themeVM.activeChromeTheme.makeGlobalBackground())"],
    ["cl-t", "    }"],
    ["cl-t", "}"],
    ["cl-t", " "],
    ["cl-m", "// Plugins contribute panels, rails, toolbars and sidebars."],
    ["cl-m", "// Lumi keeps each workspace window independent."],
  ];

  function codeEditor() {
    const gutter = CODE_LINES.map((_, i) => `<span class="line-num">${i + 1}</span>`).join("");
    const lines = CODE_LINES.map(([c, t]) => `<span class="cl ${c}">${t}</span>`).join("");
    return `<div class="code-editor">
      <div class="code-gutter">${gutter}</div>
      <div class="code-lines">${lines}</div>
    </div>`;
  }

  function tabItem(name, selected) {
    return `<div class="tab-item${selected ? " selected" : ""}"><svg class="swift-icon" viewBox="0 0 24 24"><path d="M12 2L2 7l10 5 10-5-10-5z"/></svg> ${name} <span class="close-x">✕</span></div>`;
  }

  const TABS = ["ContentView.swift", "AgentTurnService.swift", "RemoteProviderSettingsView.swift"];

  function tabStrip(selectedIndex) {
    return `<div class="tab-strip">${TABS.map((n, i) => tabItem(n, i === selectedIndex)).join("")}</div>`;
  }

  function breadcrumb(last) {
    return `<div class="breadcrumb">
      <span>LumiApp</span><span class="sep">›</span><span>Core</span><span class="sep">›</span><span>Views</span><span class="sep">›</span><span class="last">${last}</span>
    </div>`;
  }

  function treeRow(depth, icon, name, opts) {
    const o = opts || {};
    const chevron = o.noChevron
      ? '<span class="chevron" style="visibility:hidden">▸</span>'
      : `<span class="chevron">${o.collapsed ? "▸" : "▾"}</span>`;
    const flip = icon === "swift" && o.noChevron;
    return `<div class="tree-row${o.selected ? " selected" : ""}" style="padding-left:${7 + depth * 12}px">${chevron}<svg class="icon ${icon}" viewBox="0 0 24 24">${flip ? '<path d="M12 2L2 7l10 5 10-5-10-5zM2 17l10 5 10-5M2 12l10 5 10-5"/>' : I[icon]}</svg> ${name}</div>`;
  }

  /* ===================== Views ===================== */

  function workspaceView(p) {
    const tree = [
      treeRow(0, "folder", "LumiApp"),
      treeRow(1, "folder", "Core"),
      treeRow(2, "folder", "Views"),
      treeRow(3, "swift", "ContentView.swift", { selected: true, noChevron: true }),
      treeRow(3, "swift", "StatusBar.swift", { noChevron: true }),
      treeRow(1, "folder", "Plugins"),
      treeRow(2, "folder", "AgentChatPlugin"),
      treeRow(3, "swift", "InputAreaView.swift", { noChevron: true }),
      treeRow(3, "swift", "MessageListView.swift", { noChevron: true }),
      treeRow(1, "doc", "README.md", { noChevron: true }),
    ].join("");

    const body = `${activityBar(0)}
      <div class="rail">
        <div class="rail-header">${ico("folder")} ${p.explorer}</div>
        <div class="rail-content">${tree}</div>
      </div>
      <div class="editor-panel">
        ${tabStrip(0)}
        ${breadcrumb("ContentView.swift")}
        ${codeEditor()}
      </div>
      ${agentSidebar(p, p.input1, false)}`;

    return frame("Lumi", body, statusBar(p));
  }

  function agentView(p) {
    const convs = p.convs
      .map(
        ([t, d], i) =>
          `<div class="conv-row${i === 0 ? " selected" : ""}"><div class="conv-title">${t}</div><div class="conv-detail">${d}</div></div>`
      )
      .join("");

    const body = `${activityBar(0)}
      <div class="rail">
        <div class="rail-header">${ico("chat")} ${p.conversations}</div>
        <div class="rail-content">${convs}</div>
      </div>
      <div class="editor-panel">
        ${tabStrip(1)}
        ${breadcrumb("AgentTurnService.swift")}
        ${codeEditor()}
      </div>
      ${agentSidebar(p, p.input2, true)}`;

    return frame("Lumi", body, statusBar(p));
  }

  function devLayoutView(p) {
    const results = [
      ["ToolCallExecutor.swift", "42", "execute pending tool calls"],
      ["AgentTurnService.swift", "118", "await toolCallExecutor.run"],
      ["PermissionRequest.swift", "9", "riskLevel: CommandRiskLevel"],
      ["ToolService.swift", "76", "authorizationState"],
    ]
      .map(
        ([f, n, t]) =>
          `<div class="result-row">
            <div class="result-file"><svg viewBox="0 0 24 24"><path d="M12 2L2 7l10 5 10-5-10-5z"/></svg> ${f} <span class="lnum">${n}</span></div>
            <div class="result-text">${t}</div>
          </div>`
      )
      .join("");

    const terminal = [
      ["tl-s", "$ swift test --filter EditorPanelTests"],
      ["tl-t", "Test Suite 'EditorPanelTests' started"],
      ["tl-g", "Test Case '- testBottomPanelRestoresHeight' passed (0.082 seconds)"],
      ["tl-g", "Test Case '- testTerminalSessionStaysMounted' passed (0.094 seconds)"],
      ["tl-g", "Executed 12 tests, with 0 failures in 1.241 seconds"],
    ]
      .map(([c, t]) => `<span class="${c}">${t}</span>`)
      .join("");

    const body = `${activityBar(0)}
      <div class="rail">
        <div class="rail-header">${ico("search")} ${p.search}</div>
        <div class="rail-content">
          <div class="search-field">${ico("search")} ToolCallExecutor</div>
          ${results}
        </div>
      </div>
      <div class="editor-panel">
        ${tabStrip(2)}
        ${breadcrumb("RemoteProviderSettingsView.swift")}
        ${codeEditor()}
        <div class="bottom-panel" style="height:184px">
          <div class="bottom-tabs">
            <span class="btab selected">${ico("terminal")} ${p.tabs.terminal}</span>
            <span class="btab">${ico("warning")} ${p.tabs.problems}</span>
            <span class="btab">${ico("search")} ${p.tabs.search}</span>
            <span class="btab">${ico("symbols")} ${p.tabs.symbols}</span>
          </div>
          <div class="terminal-content">${terminal}</div>
        </div>
      </div>`;

    return frame("Lumi", body, statusBar(p));
  }

  function systemView(p) {
    const card = (iconName, label, value, color, points) => `<div class="metric-card">
      <div class="card">
        <div class="metric-header">
          <span class="label"><svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${I[iconName]}</svg> ${label}</span>
          <span class="value" style="color:${color}">${value}</span>
        </div>
        <div class="spark-wrap">
          <svg viewBox="0 0 330 112" preserveAspectRatio="none"><polyline points="${points}" stroke="${color}"/></svg>
        </div>
      </div>
    </div>`;

    const modes = [
      [true, "file", p.largeFiles, p.items(24)],
      [false, "folder", p.dirAnalysis, p.scanning],
      [false, "gear", p.systemCleanup, "8.6 GB"],
      [false, "wrench", p.xcodeCleanup, "14.2 GB"],
    ]
      .map(
        ([sel, iconName, label, val]) =>
          `<div class="mode-row${sel ? " selected" : ""}">${ico(iconName)} ${label} <span class="val">${val}</span></div>`
      )
      .join("");

    const files = [
      ["DerivedData", "8.4 GB"],
      ["Simulator Caches", "5.1 GB"],
      ["Build Archives", "3.7 GB"],
    ]
      .map(([n, s]) => `<div class="file-row">${ico("folder", ' fill="var(--c-secondary)" stroke="none"')} ${n} <span class="size">${s}</span></div>`)
      .join("");

    const main = `<div style="flex:1;display:flex;flex-direction:column;background:var(--c-window);min-width:0">
      <div style="display:flex;align-items:center;justify-content:space-between;padding:0 20px;height:52px;background:rgba(255,255,255,0.035)">
        <span style="display:flex;align-items:center;gap:8px;font-size:15px;font-weight:600;color:#fff">
          <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${I.device}</svg>
          ${p.deviceInfo}
        </span>
        <span style="font-size:12px;font-weight:500;color:var(--c-secondary)">${p.liveSample}</span>
      </div>
      <div style="flex:1;display:flex;align-items:flex-start;gap:18px;padding:20px;background:var(--c-panel)">
        <div class="metric-col">
          ${card("cpu", p.cpu, "38%", "#30d158", "0,74.7 41.25,59.7 82.5,65.3 123.75,43.3 165,50 206.25,26.7 247.5,48 288.75,39.3 330,45")}
          ${card("memory", p.memory, "12.4 GB", "#7c6fff", "0,56 41.25,46.7 82.5,42.7 123.75,39.3 165,34 206.25,37.3 247.5,32 288.75,28.7 330,25.3")}
        </div>
        <div class="metric-col">
          ${card("wifi", p.network, "42 MB/s", "#0a84ff", "0,86 41.25,74.7 82.5,56 123.75,65.3 165,34 206.25,50 247.5,28.7 288.75,42.7 330,32")}
          ${card("disk", p.diskIO, "128 MB/s", "#ff9f0a", "0,93.3 41.25,86 82.5,78.7 123.75,59.7 165,70 206.25,46.7 247.5,56 288.75,28.7 330,50")}
        </div>
        <div class="card" style="flex:1;min-width:0;display:flex;flex-direction:column;gap:16px;">
          <div style="display:flex;align-items:center;justify-content:space-between">
            <span style="display:flex;align-items:center;gap:8px;font-size:15px;font-weight:600;color:#fff">
              <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${I.disk}</svg>
              ${p.diskManager}
            </span>
            <span style="font-size:13px;font-weight:500;color:#30d158">${p.free(312)}</span>
          </div>
          <div class="disk-ring-wrap">
            <div class="disk-ring">
              <svg viewBox="0 0 150 150">
                <circle class="track" cx="75" cy="75" r="57"/>
                <circle class="fill" cx="75" cy="75" r="57" stroke-dasharray="358" stroke-dashoffset="115"/>
              </svg>
              <div class="center"><span class="pct">68%</span><span class="lbl">${p.used}</span></div>
            </div>
            <div style="display:flex;flex-direction:column;gap:10px;flex:1">${modes}</div>
          </div>
          <div style="display:flex;flex-direction:column;gap:8px">${files}</div>
        </div>
      </div>
      ${statusBar(p)}
    </div>`;

    return frame("Lumi", `${activityBar(4)}${main}`);
  }

  function databaseView(p) {
    const conns = [
      ["Local App Store", "SQLite", true],
      ["Analytics Redis", "Redis", false],
      ["Staging Postgres", "PostgreSQL", false],
    ]
      .map(
        ([name, type, sel]) =>
          `<div class="conn-row${sel ? " selected" : ""}" style="margin:0 10px 6px">
            <svg viewBox="0 0 24 24"><rect x="2" y="2" width="20" height="8" rx="2"/><rect x="2" y="14" width="20" height="8" rx="2"/><line x1="6" y1="6" x2="6.01" y2="6"/><line x1="6" y1="18" x2="6.01" y2="18"/></svg>
            <div class="conn-info"><span>${name}</span><span class="conn-type">${type}</span></div>
          </div>`
      )
      .join("");

    const tableNames = ["conversations", "messages", "tool_calls", "projects", "settings"];
    const tables = tableNames
      .map(
        (n, i) =>
          `<div class="tbl-row${i === 1 ? " selected" : ""}">${ico("table")} ${n} <span class="chev">›</span></div>`
      )
      .join("");

    const sql = ["SELECT id, role, content, created_at", "FROM messages", "WHERE conversation_id = :current", "ORDER BY created_at DESC", "LIMIT 50;"]
      .map((l) => `<div class="sql-line">${l}</div>`)
      .join("");

    const rows = [
      ["1042", "assistant", "Updated the editor layout...", "12:48"],
      ["1041", "tool", "read_file ContentView.swift", "12:47"],
      ["1040", "user", "Refactor the bottom panel", "12:46"],
      ["1039", "assistant", "I found the relevant plugin", "12:44"],
      ["1038", "tool", "swift test --filter...", "12:43"],
    ]
      .map(([id, role, content, time]) => `<tr><td class="mono">${id}</td><td>${role}</td><td>${content}</td><td>${time}</td></tr>`)
      .join("");

    const main = `<div style="flex:1;display:flex;flex-direction:column;background:var(--c-panel);min-width:0">
      <div style="display:flex;align-items:center;justify-content:space-between;padding:0 18px;height:52px;background:rgba(255,255,255,0.035)">
        <span style="display:flex;align-items:center;gap:8px;font-size:15px;font-weight:600;color:#fff">
          <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${I.database}</svg>
          Local App Store
        </span>
        <span style="display:flex;align-items:center;gap:6px;font-size:12px;font-weight:500;color:var(--c-secondary)">
          <span style="width:8px;height:8px;border-radius:50%;background:#30d158"></span> ${p.connected}
        </span>
      </div>
      <div style="flex:1;display:flex;gap:18px;padding:18px;min-height:0">
        <div class="card" style="width:250px;flex-shrink:0;display:flex;flex-direction:column;gap:12px">
          <div style="display:flex;align-items:center;justify-content:space-between;font-size:14px;font-weight:600;color:#fff">
            ${p.tables} <span style="font-weight:400;color:var(--c-secondary)">12</span>
          </div>
          ${tables}
        </div>
        <div style="flex:1;display:flex;flex-direction:column;gap:14px;min-width:0">
          <div class="card" style="flex-shrink:0">
            <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:10px">
              <span style="font-size:14px;font-weight:600;color:#fff">${p.query}</span>
              <button class="run-btn">${ico("play")} ${p.run}</button>
            </div>
            <div style="padding:14px;background:rgba(0,0,0,0.18);border-radius:8px">${sql}</div>
          </div>
          <div class="card" style="flex:1;min-height:0;display:flex;flex-direction:column;gap:12px">
            <div style="display:flex;align-items:center;justify-content:space-between">
              <span style="font-size:14px;font-weight:600;color:#fff">${p.results}</span>
              <span style="font-size:12px;font-weight:500;color:var(--c-secondary)">${p.rows(50)}</span>
            </div>
            <table class="db-table">
              <thead><tr><th class="mono" style="width:76px">id</th><th style="width:110px">role</th><th>content</th><th style="width:110px">created_at</th></tr></thead>
              <tbody>${rows}</tbody>
            </table>
          </div>
        </div>
      </div>
      ${statusBar(p)}
    </div>`;

    const sidebar = `<div style="width:260px;display:flex;flex-direction:column;background:var(--c-rail);flex-shrink:0">
      <div style="padding:16px 14px 12px;font-size:15px;font-weight:600;color:#fff">${p.connections}</div>
      ${conns}
      <div style="flex:1"></div>
      <div style="padding:14px"><button class="add-btn">${ico("plus", ' fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round"')} ${p.addConnection}</button></div>
    </div>`;

    return frame("Lumi", `${activityBar(2)}${sidebar}${main}`);
  }

  function settingsView(p) {
    const nav = [
      ["info", p.navAbout, false],
      ["gear", p.navGeneral, false],
      ["code", p.navEditor, false],
      ["keyboard", p.navShortcuts, false],
      ["cpu", p.navLocalModels, false],
      ["cloud", p.navRemoteProviders, true],
      ["wrench", p.navPlugins, false],
      ["palette", p.navTheme, false],
    ]
      .map(
        ([iconName, label, sel]) =>
          `<div class="settings-nav-item${sel ? " selected" : ""}">${ico(iconName)} ${label}</div>`
      )
      .join("");

    const providers = [
      ["O", "OpenAI", "GPT-5.5, GPT-5.4", true],
      ["A", "Anthropic", "Claude Opus, Sonnet", false],
      ["G", "Google", "Gemini Pro", false],
      ["X", "xAI", "Grok", false],
      ["D", "DeepSeek", p.reasoning, false],
    ]
      .map(
        ([a, name, detail, sel]) =>
          `<div class="provider-row${sel ? " selected" : ""}"><div class="provider-avatar">${a}</div><div class="provider-info"><span>${name}</span><span class="detail">${detail}</span></div></div>`
      )
      .join("");

    const models = [
      ["gpt-5.5", p.modelDesc55, true, [p.tools, p.vision]],
      ["gpt-5.4", p.modelDesc54, false, [p.tools, p.vision]],
      ["gpt-5.4-mini", p.modelDescMini, false, [p.tools]],
      ["gpt-5.3-codex", p.modelDescCodex, false, [p.tools]],
    ]
      .map(([name, desc, sel, tags]) => {
        const pills = tags.map((t) => `<span class="pill">${t}</span>`).join("");
        return `<div class="model-row${sel ? " selected" : ""}">
          <svg class="check" viewBox="0 0 24 24">${sel ? I.check : I.circle}</svg>
          <div class="model-info"><span class="name">${name}</span><span class="desc">${desc}</span></div>
          ${pills}
        </div>`;
      })
      .join("");

    const pluginPills = p.pluginNames.map((n) => `<span class="plugin-pill">${n}</span>`).join("");

    const body = `
      <div class="settings-sidebar">
        <div class="settings-logo">${ico("layers", ' fill="none" stroke="var(--c-accent)" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"')}<span>Lumi</span></div>
        <div style="height:1px;background:var(--c-line)"></div>
        <div class="settings-nav">${nav}</div>
      </div>
      <div style="flex:1;display:flex;flex-direction:column;gap:16px;padding:24px;background:var(--c-panel);overflow:hidden;min-width:0">
        <div>
          <h1 style="font-size:24px;font-weight:700;color:#fff;margin-bottom:4px">${p.remoteProviders}</h1>
          <p style="font-size:13px;color:var(--c-secondary)">${p.chooseProvider}</p>
        </div>
        <div style="display:flex;align-items:flex-start;gap:18px">
          <div class="card" style="width:300px;flex-shrink:0;display:flex;flex-direction:column;gap:14px">
            <div style="display:flex;align-items:center;gap:8px;font-size:14px;font-weight:600;color:#fff">
              <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${I.cloud}</svg>
              ${p.cloudProviders}
            </div>
            ${providers}
          </div>
          <div style="flex:1;display:flex;flex-direction:column;gap:18px;min-width:0">
            <div class="card" style="display:flex;flex-direction:column;gap:14px">
              <div style="display:flex;align-items:center;gap:8px;font-size:14px;font-weight:600;color:#fff">
                <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${I.key}</svg>
                ${p.apiKey}
              </div>
              <div class="api-key-row">
                ${ico("lock", ' fill="var(--c-orange)" stroke="none"')}
                sk-proj-••••••••••••••••••••••••
                <span class="check">${ico("check", ' width="18" height="18" fill="none" stroke="#30d158" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"')}</span>
              </div>
            </div>
            <div class="card" style="display:flex;flex-direction:column;gap:14px">
              <div style="display:flex;align-items:center;gap:8px;font-size:14px;font-weight:600;color:#fff">
                <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${I.cpu}</svg>
                ${p.availableModels}
              </div>
              ${models}
            </div>
          </div>
        </div>
        <div class="card plugin-strip">
          <span class="label">
            <svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${I.wrench}</svg>
            ${p.enabledPlugins}
          </span>
          ${pluginPills}
        </div>
      </div>`;

    return frame(p.settingsWindow, body);
  }

  /* ===================== Entry ===================== */

  const VIEWS = {
    workspace: workspaceView,
    agent: agentView,
    layout: devLayoutView,
    system: systemView,
    database: databaseView,
    settings: settingsView,
  };

  window.renderLumi = function (cfg) {
    const p = PACKS[cfg.lang] || PACKS.en;
    const view = VIEWS[cfg.view] || workspaceView;
    const app = document.getElementById("app");
    const settings = cfg.view === "settings";
    app.className = "mac-window" + (settings ? " settings-window" : "");
    app.innerHTML = view(p);
  };
})();
