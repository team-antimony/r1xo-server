// CoDOL bot chat lines -- THIS FILE IS GBK-ENCODED ON PURPOSE.
// Every string below is sent verbatim to the CLIENT through sayAll(), and the C1
// client decodes on-screen text as GBK (see lobby/docs/CODOL_ENGLISH_UI.md:181).
// Do NOT re-save this file as UTF-8: in-game chat turns into mojibake.
// Server-log text stays in UTF-8 files (e.g. _codol_bots.gsc).
// Provenance: moved out of _codol_bots.gsc on 2026-10-05 to fix chat encoding.
// 2026-10-05: pools expanded and mixed CN + EN (user request).

// By the killer's weapon kind: AR/LMG = camper, SMG/shotgun = rusher, sniper = hardscoper.
codolTrashComplainLines( kind )
{
	lines = [];
	if ( kind == "sniper" )
	{
		lines[lines.size] = "狙狗";
		lines[lines.size] = "只会蹲着架狙?";
		lines[lines.size] = "架个狙了不起?";
		lines[lines.size] = "狙狗别跑";
		lines[lines.size] = "又架又蹲的";
		lines[lines.size] = "就那一枪?";
		lines[lines.size] = "狙击狗别叫";
		lines[lines.size] = "开镜大佬是吧";
		lines[lines.size] = "hardscope noob";
		lines[lines.size] = "scope camper";
		lines[lines.size] = "skill issue";
		lines[lines.size] = "nice hardscope";
		lines[lines.size] = "sniper noob";
		lines[lines.size] = "camping much?";
	}
	else if ( kind == "smg" || kind == "shotgun" )
	{
		lines[lines.size] = "冲你妈呢";
		lines[lines.size] = "就会无脑冲?";
		lines[lines.size] = "霰弹狗";
		lines[lines.size] = "别贴脸行不行";
		lines[lines.size] = "莽夫是吧";
		lines[lines.size] = "喷子哥别叫";
		lines[lines.size] = "贴脸怪";
		lines[lines.size] = "一套带走是吧";
		lines[lines.size] = "rush much?";
		lines[lines.size] = "shotgun noob";
		lines[lines.size] = "spray and pray";
		lines[lines.size] = "get off my face";
		lines[lines.size] = "smg sweat";
		lines[lines.size] = "rat";
	}
	else if ( kind == "lmg" || kind == "ar" )
	{
		lines[lines.size] = "架点狗";
		lines[lines.size] = "只会架点?";
		lines[lines.size] = "蹲着不累吗";
		lines[lines.size] = "拿把破枪就狂?";
		lines[lines.size] = "机枪狗";
		lines[lines.size] = "蹲坑冠军";
		lines[lines.size] = "守株待兔是吧";
		lines[lines.size] = "点位狗";
		lines[lines.size] = "camper";
		lines[lines.size] = "corner camper";
		lines[lines.size] = "lmg noob";
		lines[lines.size] = "hold a lane much?";
		lines[lines.size] = "boring camper";
		lines[lines.size] = "sit there all day?";
	}
	else
	{
		lines[lines.size] = "阴间";
		lines[lines.size] = "有本事正面刚";
		lines[lines.size] = "苟着有意思?";
		lines[lines.size] = "就会偷屁股";
		lines[lines.size] = "背刺狗";
		lines[lines.size] = "老六就是你";
		lines[lines.size] = "play fair";
		lines[lines.size] = "flank all day?";
		lines[lines.size] = "sneaky rat";
	}
	return lines;
}

// Rage: the weapon-kind lines plus a few generic ones.
codolTrashRageLines( kind )
{
	lines = codolTrashComplainLines( kind );
	lines[lines.size] = "你是不是开挂?";
	lines[lines.size] = "nm 这也能打中我";
	lines[lines.size] = "ping 有问题吧";
	lines[lines.size] = "别追了别追了";
	lines[lines.size] = "????????";
	lines[lines.size] = "我怀疑你透视";
	lines[lines.size] = "这不科学";
	lines[lines.size] = "你是不是自瞄?";
	lines[lines.size] = "服了你个老六";
	lines[lines.size] = "难受住";
	lines[lines.size] = "hacker?";
	lines[lines.size] = "nice aimbot";
	lines[lines.size] = "wtf was that";
	lines[lines.size] = "lag?";
	lines[lines.size] = "are you cheating?";
	lines[lines.size] = "no way that hit me";
	lines[lines.size] = "tilted";
	return lines;
}

codolTrashTauntLines()
{
	lines = [];
	lines[lines.size] = "fw";
	lines[lines.size] = "ez";
	lines[lines.size] = "noob";
	lines[lines.size] = "就这?";
	lines[lines.size] = "fw fw";
	lines[lines.size] = "太弱了";
	lines[lines.size] = "下一个";
	lines[lines.size] = "gg ez";
	lines[lines.size] = "菜就多练";
	lines[lines.size] = "你还得练";
	lines[lines.size] = "笑死";
	lines[lines.size] = "拿捏";
	lines[lines.size] = "再见";
	lines[lines.size] = "轻松";
	lines[lines.size] = "get rekt";
	lines[lines.size] = "too easy";
	lines[lines.size] = "next";
	lines[lines.size] = "sit";
	lines[lines.size] = "free";
	lines[lines.size] = "cya";
	return lines;
}

// Kill notify line shown in chat, e.g. "<name>: 已完成 7 杀!".
codolKillNotifyText( total )
{
	return "已完成 " + total + " 杀!";
}
