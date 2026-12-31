import Foundation

/// 五語：繁中、英、日、韓、西。其他語言用英文。
private let lang: Int = {
  let a = ProcessInfo.processInfo.arguments
  let l = a.firstIndex(of: "-lang").flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil } ?? Locale.preferredLanguages.first ?? "en"
  return l.hasPrefix("zh") ? 0 : l.hasPrefix("ja") ? 2 : l.hasPrefix("ko") ? 3 : l.hasPrefix("es") ? 4 : 1
}()
func L(_ k: String) -> String { T[k]?[lang] ?? k }
func L(_ k: String, _ n: Int) -> String { L(k).replacingOccurrences(of: "#", with: "\(n)") }
private let T: [String: [String]] = [
  "title": ["光襲現場", "Lumibreak", "ルミブレイク", "루미브레이크", "Lumibreak"],
  "tag": ["你的房間就是戰場", "Your room is the arena", "部屋がそのまま戦場になる", "내 방이 곧 전장", "Tu cuarto es la arena"],
  "solo": ["單人：無人機來襲", "Solo: drone waves", "ソロ：ドローン襲来", "솔로: 드론 습격", "Solo: oleadas de drones"],
  "host": ["開房間", "Host a room", "部屋を作る", "방 만들기", "Crear sala"],
  "join": ["加入", "Join", "参加", "참가", "Unirse"],
  "code": ["房號", "Room code", "ルームコード", "방 코드", "Código"],
  "name": ["名字", "Name", "名前", "이름", "Nombre"],
  "best": ["最高分", "Best", "ベスト", "최고 점수", "Récord"],
  "score": ["分數", "Score", "スコア", "점수", "Puntos"],
  "wave": ["第 # 波", "Wave #", "ウェーブ #", "웨이브 #", "Oleada #"],
  "boss": ["頭目！第 # 波", "Boss! Wave #", "ボス！ウェーブ #", "보스! 웨이브 #", "¡Jefe! Oleada #"],
  "safeT": ["開始前", "Before you play", "始める前に", "시작하기 전에", "Antes de jugar"],
  "safe": ["・只在自己的房間或私人空間玩，不要在路上或公共場所玩。\n・站在原地轉身就好，不要跑、跳或倒退走。\n・先移開腳邊的東西。\n・只瞄準同意一起玩的人。\n・相機畫面只在手機上即時處理，不會儲存或上傳。",
           "• Play only in a private space, never on streets or in public.\n• Stay in one spot and turn. Don't run, jump or walk backwards.\n• Clear the floor around you first.\n• Aim only at people who agreed to play.\n• Camera images are processed on this phone only. Nothing is saved or uploaded.",
           "・自宅など私的な場所だけで遊んでください。道路や公共の場所では遊ばないでください。\n・その場で向きを変えるだけにし、走る、跳ぶ、後ろ歩きはしないでください。\n・足元の物を片付けてください。\n・一緒に遊ぶと同意した人だけを狙ってください。\n・カメラ映像は端末内だけで処理し、保存も送信もしません。",
           "• 집 같은 사적인 공간에서만 플레이하세요. 도로나 공공장소는 안 됩니다.\n• 제자리에서 몸만 돌리세요. 뛰거나 뒤로 걷지 마세요.\n• 먼저 발밑을 치워 주세요.\n• 함께 놀기로 한 사람만 겨누세요.\n• 카메라 영상은 이 기기에서만 처리하며 저장하거나 전송하지 않습니다.",
           "• Juega solo en un espacio privado, nunca en la calle ni en público.\n• Quédate en un sitio y gira. No corras, saltes ni camines hacia atrás.\n• Despeja antes el suelo.\n• Apunta solo a quien aceptó jugar.\n• La imagen de la cámara se procesa solo en este teléfono. No se guarda ni se envía."],
  "ok": ["我知道了，開始", "Got it, start", "了解、始める", "확인, 시작", "Entendido, empezar"],
  "back": ["返回", "Back", "戻る", "뒤로", "Volver"],
  "searching": ["正在找房間…請確認兩支手機都開了 Wi-Fi 和藍牙", "Looking for the room… Keep Wi-Fi and Bluetooth on for both phones", "部屋を探しています…両方の端末で Wi-Fi と Bluetooth をオンにしてください", "방을 찾는 중… 두 기기의 Wi-Fi와 블루투스를 켜 주세요", "Buscando la sala… Activa Wi-Fi y Bluetooth en ambos teléfonos"],
  "netfail": ["無法使用區域網路。請到設定允許「區域網路」", "Local network unavailable. Allow Local Network in Settings", "ローカルネットワークを使えません。設定で許可してください", "로컬 네트워크를 사용할 수 없습니다. 설정에서 허용해 주세요", "Red local no disponible. Permítela en Ajustes"],
  "full": ["房間已滿或已經開始", "Room is full or already started", "満員か、すでに開始しています", "방이 가득 찼거나 이미 시작했습니다", "La sala está llena o ya empezó"],
  "hostleft": ["連線中斷", "Disconnected", "接続が切れました", "연결이 끊겼습니다", "Desconectado"],
  "alignhelp": ["大家站在一起，用手機慢慢掃過同一面牆或桌子，直到全部對位。", "Stand together and slowly scan the same wall or table until everyone is aligned.", "全員で並び、同じ壁や机をゆっくり映して位置合わせをしてください。", "함께 서서 같은 벽이나 탁자를 천천히 비추면 위치가 맞춰집니다.", "Juntos, escaneen despacio la misma pared o mesa hasta alinearse."],
  "aligned": ["已對位", "Aligned", "位置合わせ", "정렬됨", "Alineados"],
  "ffa": ["自由對戰", "Free for all", "バトルロイヤル", "개인전", "Todos contra todos"],
  "teams": ["團隊", "Teams", "チーム戦", "팀전", "Equipos"],
  "start": ["開戰", "Start", "開始", "시작", "Empezar"],
  "wait": ["等房主開始", "Waiting for the host", "ホストの開始待ち", "방장을 기다리는 중", "Esperando al anfitrión"],
  "scan": ["慢慢移動手機，掃描房間", "Move the phone slowly to scan the room", "ゆっくり動かして部屋を認識", "천천히 움직여 방을 스캔하세요", "Mueve el teléfono despacio para escanear"],
  "respawn": ["重生中", "Respawning", "復活中", "부활 중", "Reapareciendo"],
  "again": ["再來一場", "Play again", "もう一度", "다시 하기", "Otra vez"],
  "home": ["回首頁", "Home", "ホーム", "홈", "Inicio"],
  "over": ["戰鬥結束", "Match over", "バトル終了", "전투 종료", "Fin de la partida"],
  "fire": ["開火", "FIRE", "発射", "발사", "FUEGO"],
  "knockout": ["擊倒！", "Knockout!", "ダウン！", "쓰러뜨렸다!", "¡Derribado!"],
  "friendly": ["是隊友", "Teammate", "味方です", "아군입니다", "Compañero"],
  "align": ["對方還沒對位，請掃同一面牆", "Not aligned yet. Scan the same wall", "未調整です。同じ壁を映してください", "아직 정렬 전입니다. 같은 벽을 비추세요", "Sin alinear. Escaneen la misma pared"],
  "pulse": ["脈衝", "Pulse", "パルス", "펄스", "Pulso"], "lance": ["光矛", "Lance", "ランス", "랜스", "Lanza"], "scatter": ["散光", "Scatter", "スキャッター", "스캐터", "Dispersor"],
  "heal": ["補血", "Heal", "回復", "회복", "Curar"], "hack": ["入侵", "Hack", "ハック", "해킹", "Hackeo"], "shield": ["護盾", "Shield", "シールド", "보호막", "Escudo"],
  "blast": ["震波", "Blast", "衝撃波", "충격파", "Onda"], "boost": ["過載", "Overdrive", "オーバードライブ", "과부하", "Sobrecarga"],
  "fx_heal": ["補血 +120", "Healed +120", "回復 +120", "회복 +120", "Cura +120"],
  "fx_hack": ["入侵成功", "Hacked", "ハック成功", "해킹 성공", "Hackeado"],
  "fx_shield": ["護盾 +100", "Shield +100", "シールド +100", "보호막 +100", "Escudo +100"],
  "fx_blast": ["震波！", "Blast!", "衝撃波！", "충격파!", "¡Onda!"],
  "fx_boost": ["射速加倍 6 秒", "Double fire rate 6s", "連射2倍 6秒", "연사 2배 6초", "Cadencia doble 6 s"],
]
