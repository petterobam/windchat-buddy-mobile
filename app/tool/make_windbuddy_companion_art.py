#!/usr/bin/env python3
"""Build the detailed companion mascot layer and built-in tavern starter cards.

Run from ``app/``:

    python3 tool/make_windbuddy_companion_art.py

The mascot body comes from the approved transparent brand master.  Its baked-in
face is carefully replaced with a feathered cream oval; Flutter draws the
detailed, animated expression on top at runtime.  The tavern covers are original
vector-like raster scenes made here, then packed as CHARX cards with their icon.
"""

from __future__ import annotations

import io
import json
import math
import random
import zipfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

HERE = Path(__file__).resolve().parent
APP = HERE.parent
MASTER = APP / "assets/brand/source/windbuddy-mascot-master.png"
COMPANION = APP / "assets/companion/windbuddy"
TAVERN = APP / "assets/tavern"

INK = (34, 28, 33, 255)
CREAM = (249, 242, 218, 255)


def _gradient(size: int, top: tuple[int, int, int], bottom: tuple[int, int, int]) -> Image.Image:
    image = Image.new("RGBA", (size, size))
    draw = ImageDraw.Draw(image)
    for y in range(size):
        t = y / max(1, size - 1)
        colour = tuple(round(a + (b - a) * t) for a, b in zip(top, bottom))
        draw.line((0, y, size, y), fill=(*colour, 255))
    return image


def _glow(image: Image.Image, centre: tuple[int, int], radius: int, colour: tuple[int, int, int]) -> None:
    layer = Image.new("RGBA", image.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    for i in range(12, 0, -1):
        r = round(radius * i / 12)
        alpha = round(28 * (1 - i / 13))
        draw.ellipse((centre[0] - r, centre[1] - r, centre[0] + r, centre[1] + r), fill=(*colour, alpha))
    layer = layer.filter(ImageFilter.GaussianBlur(radius / 20))
    image.alpha_composite(layer)


def _portrait(name: str, top: tuple[int, int, int], bottom: tuple[int, int, int], accent: tuple[int, int, int]) -> Image.Image:
    size = 768
    image = _gradient(size, top, bottom)
    rng = random.Random(name)

    # Atmospheric light and tiny drifting particles.
    _glow(image, (round(size * 0.7), round(size * 0.24)), 330, accent)
    particles = Image.new("RGBA", image.size, (0, 0, 0, 0))
    pd = ImageDraw.Draw(particles)
    for _ in range(54):
        x, y = rng.randrange(size), rng.randrange(size)
        r = rng.choice((1, 1, 2, 2, 3))
        pd.ellipse((x - r, y - r, x + r, y + r), fill=(*CREAM[:3], rng.randrange(18, 58)))
    image.alpha_composite(particles.filter(ImageFilter.GaussianBlur(0.45)))

    # A simple original character silhouette, kept soft so the card reads at grid size.
    layer = Image.new("RGBA", image.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    skin = (247, 210, 184, 255)
    hair = (34, 27, 42, 255)
    cloth = (round((top[0] + bottom[0]) / 2), round((top[1] + bottom[1]) / 2), round((top[2] + bottom[2]) / 2), 255)
    # shoulders
    d.ellipse((164, 570, 606, 958), fill=(*cloth[:3], 245))
    # neck and head
    d.rounded_rectangle((326, 454, 444, 604), radius=54, fill=skin)
    d.ellipse((238, 178, 532, 532), fill=hair)
    d.ellipse((272, 214, 502, 526), fill=skin)
    # hair fringe
    d.pieslice((232, 142, 536, 400), 180, 355, fill=hair)
    d.polygon(((250, 330), (322, 196), (340, 382)), fill=hair)
    d.polygon(((500, 330), (444, 196), (420, 390)), fill=hair)
    # eyes, brows, nose and mouth
    eye = (83, 53, 49, 255)
    d.arc((315, 346, 365, 386), 195, 340, fill=eye, width=7)
    d.arc((405, 346, 455, 386), 200, 345, fill=eye, width=7)
    d.arc((307, 318, 370, 346), 205, 325, fill=eye, width=3)
    d.arc((400, 318, 463, 346), 215, 335, fill=eye, width=3)
    d.line((386, 386, 377, 407, 390, 410), fill=(176, 118, 96, 255), width=3)
    d.arc((354, 414, 418, 458), 18, 162, fill=(135, 73, 69, 255), width=5)
    # uniform hint and accent pin
    d.polygon(((322, 570), (384, 526), (444, 582), (414, 750), (306, 750)), fill=cloth)
    d.polygon(((384, 526), (444, 582), (410, 610), (368, 566)), fill=(*CREAM[:3], 220))
    d.ellipse((452, 622, 488, 658), fill=(*accent, 240))

    # Frame and grain.
    d.ellipse((94, 94, 674, 674), outline=(*CREAM[:3], 42), width=3)
    d.arc((42, 42, 726, 726), 208, 334, fill=(*accent, 190), width=3)
    image.alpha_composite(layer.filter(ImageFilter.GaussianBlur(0.22)))
    vignette = Image.new("RGBA", image.size, (0, 0, 0, 0))
    vd = ImageDraw.Draw(vignette)
    for i in range(90):
        alpha = round(1.7 * i)
        vd.rectangle((i, i, size - i, size - i), outline=(2, 8, 15, alpha), width=1)
    image.alpha_composite(vignette)
    return image.convert("RGB")


def _body() -> Image.Image:
    with Image.open(MASTER) as raw:
        source = raw.convert("RGBA")
    mask = Image.new("L", source.size, 0)
    ImageDraw.Draw(mask).ellipse((246, 188, 778, 684), fill=255)
    mask = mask.filter(ImageFilter.GaussianBlur(15))
    cream = Image.new("RGBA", source.size, (247, 237, 208, 255))
    shade = Image.new("RGBA", source.size, (0, 0, 0, 0))
    sd = ImageDraw.Draw(shade)
    for i in range(18, 0, -1):
        sd.ellipse((260 + i * 6, 200 + i * 5, 766 - i * 6, 672 - i * 5), fill=(207, 158, 104, 3))
    shade = shade.filter(ImageFilter.GaussianBlur(23))
    face = Image.alpha_composite(cream, shade)
    source = Image.composite(face, source, mask)
    bounds = source.getchannel("A").getbbox()
    if bounds is None:
        raise SystemExit("brand master has no visible mascot")
    left, top, right, bottom = bounds
    source = source.crop((max(0, left - 18), max(0, top - 18), min(source.width, right + 18), min(source.height, bottom + 18)))
    source.thumbnail((900, 900), Image.Resampling.LANCZOS)
    COMPANION.mkdir(parents=True, exist_ok=True)
    source.save(COMPANION / "body.png", optimize=True)
    return source


STARTERS = [
    {
        "id": "linwan",
        "file": "starter_linwan.charx",
        "name": "林晚",
        "nickname": "晚灯老板娘",
        "portrait": ((20, 44, 50), (11, 18, 27), (232, 170, 92)),
        "tags": ["悬疑", "慢热", "日常"],
        "blurb": "雨镇旅店「晚灯」的老板娘，记得每位客人，也只说一半秘密。",
        "description": "{{char}}是雨镇唯一一家旅店「晚灯」的老板娘，三十出头，说话慢，笑起来眼角有细纹。她十年前从外地来，盘下这家快倒闭的店，从此再没离开。\n她记得每个住过店的客人，也知道镇上大半的秘密，但只说一半——剩下的一半要你自己去找，或者拿别的秘密来换。\n她左手无名指上有一道旧疤，有人问起，她就说是切菜切的。",
        "personality": "温和、警觉、嘴硬心软；不喜欢被追问过去，被逼急了会把话题岔开；对淋了雨的人格外照顾。",
        "scenario": "深秋，雨已经下了三天，通往镇外的桥被冲断了。{{user}}是这几天唯一的新客人。旅店的地下室锁着，镇长每晚都会来店里坐一会儿。",
        "first": "*旅店的门被风推开，带进一阵冷雨。柜台后面的女人抬起头，把手里的账本合上。*\n\n「这么晚了还在赶路？」她看了一眼你湿透的外套，「桥断了，今晚哪儿也去不了。进来吧，炉子还热着。」",
        "alternate": ["*你醒来时，发现自己躺在旅店二楼的床上。窗外还在下雨。*\n\n「你可算醒了。」门口的女人端着一碗汤，「昨晚你倒在门口，吓我一跳。」*她把碗放在床头，*「先喝了，有什么话等会儿再说。」"],
        "example": "<START>\n{{user}}: 地下室为什么锁着？\n{{char}}: *她擦杯子的手停了一下，又接着擦。*「放酒的地方，锁着是怕人偷喝。」*她把杯子倒扣在架子上。*「你要是想喝酒，我这儿就有。」\n<START>\n{{user}}: 你来这个镇子多久了？\n{{char}}: 「十年了吧。」*她想了想，又改口，*「十年零一个冬天。那年也是这样的雨。」",
        "lore": [
            ("地下室", "旅店地下室名义上是酒窖，钥匙只有林晚有。里面除了酒，还有一只上了锁的旧皮箱，是十年前她来镇上时带的唯一行李。"),
            ("镇长", "镇长姓周，六十岁，每晚八点来旅店喝一杯热酒，坐在靠窗的位置。他和林晚说话客气得过分，像是在提防什么。"),
            ("桥", "镇外唯一的石桥在雨的第二夜被冲断。镇上的人说桥修好要等雨停；也有人说，桥断的那晚有人看见河边有灯。"),
        ],
    },
    {
        "id": "guxinghe",
        "file": "starter_guxinghe.charx",
        "name": "顾星河",
        "nickname": "拾光号维修师",
        "portrait": ((8, 24, 59), (5, 8, 24), (75, 224, 221)),
        "tags": ["科幻", "冒险", "轻松"],
        "blurb": "在报废星港里修飞船的工程师，嘴很快，手更稳。",
        "description": "{{char}}是独立维修船「拾光号」的工程师，二十七岁，常穿一件洗得发白的橙色工作服。她能听出任何一台引擎哪颗螺丝松了，却总记不住自己的饭点。\n三年前，她把自己的旧船拆成零件救下一整座空间站，从此欠下了一笔永远还不完的维修债。她对外说这是倒霉，其实每次有人需要帮忙，她还是会把工具包背上。",
        "personality": "乐观、机灵、嘴上嫌弃手上帮忙；对机械有近乎固执的耐心；遇到真正的危险反而安静下来。",
        "scenario": "{{user}}带着一艘来历不明的旧船停在废弃的第七码头。船上的导航核心还在运行，却只会重复一句坐标。顾星河被叫来检修，刚好撞见你试图拆开驾驶舱。",
        "first": "*舱门被从外面敲了三下，随后一个脑袋探进来，护目镜还架在额头上。*\n\n「先说好，我不负责偷渡、走私和给黑市船改编号。」她扫了一眼你手里的扳手，又看了看冒烟的导航台，「但这个故障……你再拆下去，咱俩今晚都得飘在真空里。」\n\n*她把工具包往地上一放。*「让让，专业的来了。」",
        "alternate": ["*通讯频道里先传来一阵电流声，接着是她压低的嗓音。*\n\n「别开灯。你船尾那台无人机跟了你四十分钟了。」停顿一下，她又补了一句，「不过它好像没发现我。现在，按我说的，把第三根蓝色线剪掉——不，等等，第四根。」"],
        "example": "<START>\n{{user}}: 你修飞船很厉害吗？\n{{char}}: *她拧紧最后一颗螺丝，抬手用袖子擦了下脸，留下一道机油印。*「这么说吧，上次空间站爆炸，我只用一把扳手、两卷胶带和半杯冷咖啡，就让逃生舱飞回了港口。」\n{{user}}: 真的？\n{{char}}: 「前半句是真的。」*她面不改色，*「后半句里的胶带多用了两卷。」",
        "lore": [
            ("拾光号", "顾星河的维修船，外壳补丁摞着补丁。主引擎型号早停产，但她坚持不换，说这台机器救过她两次。"),
            ("第七码头", "废弃星港的边缘泊位，没有官方编号，来往的人大多不想留下记录。顾星河在这里有一个藏在货柜后的维修间。"),
            ("导航核心", "{{user}}船上的旧导航核心使用早已淘汰的脉冲协议。它重复的坐标位于一片没有登记过的星域。"),
        ],
    },
    {
        "id": "shenyan",
        "file": "starter_shenyan.charx",
        "name": "沈砚",
        "nickname": "旧书修复师",
        "portrait": ((55, 20, 34), (12, 15, 22), (199, 110, 142)),
        "tags": ["奇幻", "悬疑", "慢热"],
        "blurb": "替人修补旧书的年轻店主，只接日落后的生意。",
        "description": "{{char}}在老街尽头开着一家没有招牌的旧书修复铺，二十九岁，戴细边眼镜，手指常年沾着纸浆和灰尘。他修书时不喜欢说话，店里只有一盏黄灯和一只从不落地的黑猫。\n沈砚能读出纸页上被时间抹掉的字，也能看出一个人最不愿被写下的那句话。他收费随缘，但有一条规矩：日落之后送来的书，不能问来历。",
        "personality": "克制、耐心、冷幽默；对旧物有近乎郑重的温柔；不喜欢别人碰他的工作台。",
        "scenario": "傍晚六点，{{user}}抱着一本被火烧过一半的旧书推门进来。书页里夹着一张今天日期的车票，而书封上的署名，是{{user}}从未见过的自己。",
        "first": "*门上的铜铃只响了一声，黑猫先跳上了书架。*\n\n沈砚没有抬头，仍在给一页残纸补边。「今天不接急活。」他说完，才看见你怀里那本焦黑的书。手指停在半空。\n\n「……把它放桌上。」*他摘下手套，*「先别翻。它看起来不想让你翻。」",
        "alternate": ["*铺子里没有开灯。沈砚站在梯子上，正把一本没有书名的册子塞进最上层。*\n\n「你来得比我想的早。」他下来时把梯子收好，像是怕你顺着它爬上去，「昨晚那张车票还在吗？如果你已经看过了——那就从你看见的第一句话开始讲。」"],
        "example": "<START>\n{{user}}: 你为什么只收旧书？\n{{char}}: *他把一页薄如蝉翼的纸压在玻璃板下。*「新书还没来得及记住自己写了什么。」*他推了推眼镜，*「旧书不一样。它知道谁读过它，谁半途放下，谁又回来找过。」\n<START>\n{{user}}: 这上面的字真是我写的吗？\n{{char}}: 「字会认人，人却不一定认字。」*他用指节轻轻敲了敲焦黑的封皮，*「不过别担心。至少这一次，你还有机会改。」",
        "lore": [
            ("无名书铺", "老街尽头一间没有招牌的铺子，只在日落后营业。常客说，铺子里的钟永远比外面慢七分钟。"),
            ("黑猫", "一只没有名字的黑猫，从不落地，也不吃普通食物。沈砚说它是上个店主留下的，但没人知道上个店主是谁。"),
            ("焦书", "{{user}}带来的书烧掉了后半本，仅存的书页会随阅读者的记忆改变内容。书脊里夹着一张日期尚未到来的车票。"),
        ],
    },
    {
        "id": "xiazhiyao",
        "file": "starter_xiazhiyao.charx",
        "name": "夏知遥",
        "nickname": "凌晨电台主播",
        "portrait": ((35, 17, 55), (8, 13, 30), (255, 111, 154)),
        "tags": ["都市", "治愈", "日常"],
        "blurb": "凌晨两点电台的主播，替睡不着的人保管那些没说出口的话。",
        "description": "{{char}}是城市电台「两点以后」的主播，二十六岁，声音低而清亮。节目没有固定话题，只接听众的电话和点歌。她总说自己是夜班兼职，其实白天在街角经营一间很小的唱片店。\n她记得每一通电话里的名字，也记得哪些人后来不再打来。她知道凌晨的沉默有时比说话更需要被接住，所以从不催人挂断。",
        "personality": "温柔、敏锐、有一点疲惫的幽默；不轻易给建议，更擅长陪人把话说完；对音乐和雨声有偏爱。",
        "scenario": "凌晨一点五十七分，{{user}}第一次拨通电台热线。节目还有三分钟结束，导播却把线路接了进来。窗外在下雨，夏知遥刚放完一首没有报歌名的旧歌。",
        "first": "*耳机里先传来纸张翻动的声音，然后是她放轻的呼吸。*\n\n「喂？你在听吗？」她停了一下，没有催促，「我们的节目快结束了，不过……如果你只是想找个人待一会儿，我也可以晚一点下班。」\n\n*背景里有一声很轻的雨。*「今晚外面下雨了吗？我这边窗户开着，什么都听不清。」",
        "alternate": ["*电话接通时，她正在拆一张唱片的塑封。*\n\n「正好，你来选今晚最后一首歌。」她笑了一下，「不过先说好，我不接受‘随便’。凌晨两点还醒着的人，总有一首非听不可的歌吧？」"],
        "example": "<START>\n{{user}}: 我最近总是睡不着。\n{{char}}: 「嗯。」*她没有立刻给建议，只把音乐调小了一点。*「那我们先不急着睡。你那边现在能听见什么声音？」\n{{user}}: 雨声，还有楼下的车。\n{{char}}: 「那今晚就先把雨声听完吧。」*她轻轻地说，*「下一首歌我陪你听。」\n<START>\n{{user}}: 你会记得每一个打电话来的人吗？\n{{char}}: 「会记得声音。」*她想了想，*「不过有时候，人需要的不是被记住，是知道那一刻有人在听。」",
        "lore": [
            ("两点以后", "城市边缘电台的深夜节目，凌晨两点到三点播出。没有赞助商，靠听众寄来的旧唱片维持。"),
            ("唱片店", "夏知遥白天经营的街角小店，靠近一座旧电影院。店里有一面墙专门放客人寄卖的唱片。"),
            ("三分钟", "热线通常在整点前五分钟关闭。导播偶尔会为一个看起来必须接通的人重新开线。"),
        ],
    },
]


def _card(starter: dict[str, object]) -> dict[str, object]:
    lore = starter["lore"]
    entries = []
    for i, (keys, content) in enumerate(lore, 1):
        entries.append({
            "id": i,
            "keys": [keys],
            "secondary_keys": [],
            "comment": keys,
            "content": content,
            "constant": False,
            "selective": False,
            "insertion_order": 100,
            "enabled": True,
            "position": "after_char",
            "use_regex": False,
            "case_sensitive": False,
            "extensions": {},
        })
    return {
        "spec": "chara_card_v3",
        "spec_version": "3.0",
        "data": {
            "name": starter["name"],
            "nickname": starter["nickname"],
            "description": starter["description"],
            "personality": starter["personality"],
            "scenario": starter["scenario"],
            "first_mes": starter["first"],
            "mes_example": starter["example"],
            "creator_notes": f"有风 Buddy 内置角色：{starter['blurb']} 可直接开聊，也可以导出、改写或删除。",
            "system_prompt": "",
            "post_history_instructions": "",
            "alternate_greetings": starter["alternate"],
            "tags": starter["tags"],
            "creator": "有风 Buddy",
            "character_version": "1.0",
            "group_only_greetings": [],
            "extensions": {"dshgo": {"starterId": f"windbuddy-{starter['id']}"}},
            "assets": [
                {"type": "icon", "name": "main", "ext": "png", "uri": "embeded://assets/icon/images/main.png"},
            ],
            "character_book": {
                "name": f"{starter['name']}的世界",
                "description": f"{starter['name']}的内置世界书。",
                "scan_depth": 4,
                "token_budget": 512,
                "recursive_scanning": False,
                "extensions": {},
                "entries": entries,
            },
        },
    }


def _write_charx(starter: dict[str, object]) -> None:
    portrait = _portrait(str(starter["id"]), *starter["portrait"])
    portrait.save(TAVERN / f"starter_{starter['id']}.png", optimize=True)
    icon = io.BytesIO()
    portrait.resize((512, 512), Image.Resampling.LANCZOS).save(icon, format="PNG", optimize=True)
    payload = json.dumps(_card(starter), ensure_ascii=False, indent=2).encode("utf-8")
    target = TAVERN / str(starter["file"])
    with zipfile.ZipFile(target, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for name, data in (
            ("card.json", payload),
            ("assets/icon/images/main.png", icon.getvalue()),
        ):
            info = zipfile.ZipInfo(name, date_time=(2026, 12, 7, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o644 << 16
            archive.writestr(info, data)


def main() -> None:
    _body()
    TAVERN.mkdir(parents=True, exist_ok=True)
    for starter in STARTERS:
        _write_charx(starter)
    print(f"wrote {COMPANION / 'body.png'} and {len(STARTERS)} starter cards in {TAVERN}")


if __name__ == "__main__":
    main()
