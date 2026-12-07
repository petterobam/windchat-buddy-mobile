// The cards that ship with 酒馆. They are ordinary CHARX files, so choosing one
// imports exactly the same kind of card as a file the person brings later.

class TavernStarterCharacter {
  const TavernStarterCharacter({
    required this.id,
    required this.asset,
    required this.cover,
    required this.name,
    required this.role,
    required this.tagline,
    required this.tags,
  });

  final String id;
  final String asset;
  final String cover;
  final String name;
  final String role;
  final String tagline;
  final List<String> tags;
}

const tavernStarterCharacters = [
  TavernStarterCharacter(
    id: 'windbuddy-linwan',
    asset: 'assets/tavern/starter_linwan.charx',
    cover: 'assets/tavern/starter_linwan.png',
    name: '林晚',
    role: '雨镇旅店老板娘',
    tagline: '雨夜、旧旅店，以及只肯说一半的往事。',
    tags: ['悬疑', '慢热', '日常'],
  ),
  TavernStarterCharacter(
    id: 'windbuddy-guxinghe',
    asset: 'assets/tavern/starter_guxinghe.charx',
    cover: 'assets/tavern/starter_guxinghe.png',
    name: '顾星河',
    role: '拾光号维修师',
    tagline: '她修得好飞船，也总能把麻烦一起拆开。',
    tags: ['科幻', '冒险', '轻松'],
  ),
  TavernStarterCharacter(
    id: 'windbuddy-shenyan',
    asset: 'assets/tavern/starter_shenyan.charx',
    cover: 'assets/tavern/starter_shenyan.png',
    name: '沈砚',
    role: '旧书修复师',
    tagline: '日落之后，别问那本书从哪里来。',
    tags: ['奇幻', '悬疑', '慢热'],
  ),
  TavernStarterCharacter(
    id: 'windbuddy-xiazhiyao',
    asset: 'assets/tavern/starter_xiazhiyao.charx',
    cover: 'assets/tavern/starter_xiazhiyao.png',
    name: '夏知遥',
    role: '凌晨电台主播',
    tagline: '把睡不着的话，交给凌晨两点以后。',
    tags: ['都市', '治愈', '日常'],
  ),
];

bool tavernHasStarter(Iterable<String> names, TavernStarterCharacter starter) => names.contains(starter.name);
