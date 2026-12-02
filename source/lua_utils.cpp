#include <Windows.h>
#pragma once

#include <GarrysMod/Lua/LuaBase.h>
#include <lua.h>
#include <vector>
#include <string>
#include <GarrysMod/Lua/Interface.h>
#include "lua_utils.h"

void luau_openlib(GarrysMod::Lua::ILuaBase* LUA, lua_lib& lib, int isGlobal)
{
	for (unsigned int i = 0; i < lib.size(); i++)
	{
		auto d = lib[i];
		LUA->PushCFunction(d->func);
		if (isGlobal)
		{
			LUA->SetField(GarrysMod::Lua::SPECIAL_GLOB, d->name);
		}
		else
		{
			LUA->SetField(-2, d->name);
		}
	}
}

bool push_cFunction(lua_lib& lib, GarrysMod::Lua::CFunc f, const char* name)
{
	luaL_Reg* info = new luaL_Reg();
	info->func = f;
	info->name = name;
	lib.push_back(info);
	return true;
}

lua_Debug* luau_getcallinfo(GarrysMod::Lua::ILuaBase* LUA)
{
	// The helper library resolves lua_getstack/lua_getinfo by a relative module path and crashes if that fails
	// (it does on the dev branch), so resolve them from the loaded lua_shared ourselves.
	static lua_Debug ar;
	typedef int (*getstack_t)(lua_State*, int, lua_Debug*);
	typedef int (*getinfo_t)(lua_State*, const char*, lua_Debug*);
	static getstack_t p_getstack = nullptr;
	static getinfo_t p_getinfo = nullptr;
	static bool resolved = false;
	if (!resolved)
	{
		resolved = true;
		HMODULE m = GetModuleHandleA("lua_shared.dll");
		if (m)
		{
			p_getstack = (getstack_t)GetProcAddress(m, "lua_getstack");
			p_getinfo = (getinfo_t)GetProcAddress(m, "lua_getinfo");
		}
	}
	memset(&ar, 0, sizeof(ar));
	strcpy(ar.short_src, "?");
	ar.currentline = -1;
	if (p_getstack && p_getinfo && LUA)
	{
		lua_State* L = LUA->GetState();
		if (p_getstack(L, 1, &ar)) { p_getinfo(L, "lS", &ar); }
	}
	return &ar;
}
