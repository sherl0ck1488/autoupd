require "lib.moonloader"
local sf = require "lib.sampfuncs"
local configuration = require "inicfg"
local events = require "lib.samp.events"
local mem = require "memory"
local encoding = require "lib.encoding"
local imgui = require 'imgui'
u8 = encoding.UTF8
local ffi = require("ffi")
ffi.cdef[[
    int OpenClipboard(void* hWndNewOwner);
    int EmptyClipboard(void);
    void* SetClipboardData(unsigned int uFormat, void* hMem);
    int CloseClipboard(void);
    void* GlobalAlloc(unsigned int uFlags, size_t dwBytes);
    void* GlobalLock(void* hMem);
    int GlobalUnlock(void* hMem);
    int MultiByteToWideChar(unsigned int CodePage, unsigned long dwFlags, const char* lpMultiByteStr, int cbMultiByte, wchar_t* lpWideCharStr, int cchWideChar);
]]

script_name("USB tools")
script_version("1.2")

local dlstatus = require("moonloader").download_status

local UPDATE_JSON_URL = "https://raw.githubusercontent.com/sherl0ck1488/autoupd/refs/heads/main/version.json"
local SCRIPT_PATH     = thisScript().path
local JSON_TEMP_PATH  = getWorkingDirectory() .. "\\usb_update.json"

local isUpdateChecked = false

function checkUpdates()
	if doesFileExist(JSON_TEMP_PATH) then
		os.remove(JSON_TEMP_PATH)
	end

	downloadUrlToFile(UPDATE_JSON_URL, JSON_TEMP_PATH, function(id, status)
		if status == dlstatus.STATUSEX_ENDDOWNLOAD then
			local f = io.open(JSON_TEMP_PATH, "r")
			if f then
				local content = f:read("*a")
				f:close()
				os.remove(JSON_TEMP_PATH)

				local latestVer = content:match('"latest"%s*:%s*"([^"]+)"')
				if latestVer and tostring(latestVer) ~= tostring(thisScript().version) then
					sampAddChatMessage("{f29746}[USB Helper]{FFFFFF} Доступна новая версия скрипта ({9aff6b}v" .. tostring(latestVer) .. "{FFFFFF}). Введите {f29746}/update{FFFFFF} для обновления.", -1)
				end
			end
		end
	end)
end


function cmdUpdate()
	sampAddChatMessage("{f29746}[USB Helper]{FFFFFF} Проверяю наличие обновлений...", -1)

	if doesFileExist(JSON_TEMP_PATH) then
		os.remove(JSON_TEMP_PATH)
	end

	downloadUrlToFile(UPDATE_JSON_URL, JSON_TEMP_PATH, function(id, status, p1, p2)
		if status == dlstatus.STATUSEX_ENDDOWNLOAD then
			local f = io.open(JSON_TEMP_PATH, "r")
			if not f then
				sampAddChatMessage("{f29746}[USB Helper]{FFFFFF} {ff7a7a}Не удалось скачать файл обновлений.", -1)
				return
			end

			local content = f:read("*a")
			f:close()
			os.remove(JSON_TEMP_PATH)

			local latestVer = content:match('"latest"%s*:%s*"([^"]+)"')
			local downloadLink = content:match('"url"%s*:%s*"([^"]+)"') or content:match('"updateurl"%s*:%s*"([^"]+)"')

			if not latestVer or not downloadLink then
				sampAddChatMessage("{f29746}[USB Helper]{FFFFFF} {ff7a7a}Не найдена версия или ссылка в файле обновлений.", -1)
				return
			end

			if tostring(latestVer) == tostring(thisScript().version) then
				sampAddChatMessage("{f29746}[USB Helper]{FFFFFF} У вас уже установлена последняя версия ({9aff6b}v" .. tostring(thisScript().version) .. "{FFFFFF}).", -1)
				return
			end

			sampAddChatMessage("{f29746}[USB Helper]{FFFFFF} Скачиваю версию {9aff6b}v" .. tostring(latestVer) .. "{FFFFFF}...", -1)
			lua_thread.create(function()
				wait(100)
				downloadUrlToFile(downloadLink, SCRIPT_PATH, function(id2, status2)
					if status2 == dlstatus.STATUSEX_ENDDOWNLOAD then
						sampAddChatMessage("{f29746}[USB Helper]{FFFFFF} Обновление успешно установлено! Перезагружаю скрипт...", -1)
						thisScript():reload()
					end
				end)
			end)
		end
	end)
end





--========================================================================================================

--переменные имгуи окон
local first_window = imgui.ImBool(false)
local second_window = imgui.ImBool(false)
local third_window = imgui.ImBool(false)
local changetextpos = false
local changeformapos = false
local changeskladpos = false
local cachedTime = ""
local cachedSector = "А-1"
local cachedMyColor = "ffffff"
local lastTimeUpdate = 0
local cachedVehName = "Неизвестно"
local lastVehicleHandle = 0
--переменные, чтоб не забагалось
local myid = -1
local myname = ""
local mysurename = ""
local locked = false
local inTargetVeh = false
local allowDepartmentSend = false
local tonn, frac
--проверка статистики
local checkstats = false
local cslvl = 0
local csorg = "Нет"
local csjob = 0
--проверка клиста
local clistChanged = false
local clistThread = nil 
local lastClistTime = 0 
--массив для трэкинга игроков
local tracks = {}
local points = {}
local marker = {}
--история поставок
local history = {}
local max_lines = 30
--массив для секторов
local KV_TABLE = {"А","Б","В","Г","Д","Ж","З","И","К","Л","М","Н","О","П","Р","С","Т","У","Ф","Х","Ц","Ч","Ш","Я"}
--
local stels = true
local lastDetectedLog = ""
local routeByFraction = {
    ["LSPD"] = "600-1",
    ["SFPD"] = "600-2",
    ["LVPD"] = "600-3",
    ["ФБР"]  = "600-4"
}
local dialogText = "{f29746}[1]{FFFFFF} - LSPD (500-1)\n{f29746}[2]{FFFFFF} - SFPD (500-2)\n{f29746}[3]{FFFFFF} - LVPD (500-3)\n{f29746}[4]{FFFFFF} - FBI (500-4)\n{f29746}[5]{FFFFFF} - Запросить сопровождение в РФК"
local ustav_window = imgui.ImBool(false)
local searchBuffer = imgui.ImBuffer(256)
local ustavLines = {} -- Таблица для строк устава
local fpLines = {}
local vzvodList = {
    {name = "ВМТО", file = "vzvod_vmto.txt", defaultText = "Раздел 1. Общие положения ВМТО.\n1.1. Боец ВМТО обязан обеспечивать снабжение базы.\n1.2. Запрещено тратить БП не по назначению."},
    {name = "СВСС", file = "vzvod_svss.txt", defaultText = "Раздел 1. Обязанности СВСС.\n1.1. Сотрудник СВСС обязан осуществлять охрану периметра.\n1.2. Оставление поста без доклада запрещено."},
    {name = "СОБР", file = "vzvod_sobr.txt", defaultText = "Раздел 1. Регламент СОБР.\n1.1. Боец СОБР обязан находиться в полной боевой готовности.\n1.2. Применение силы регламентировано законом."},
    {name = "УСБ",  file = "vzvod_usb.txt",  defaultText = "Раздел 1. Положения УСБ.\n1.1. Сотрудник УСБ осуществляет надзор за внутренним порядком.\n1.2. Раскрытие личных данных сотрудников УСБ запрещено."},
    {name = "ВА",   file = "vzvod_va.txt",   defaultText = "Раздел 1. Устав ВА.\n1.1. Военная Академия занимается обучением кадетов.\n1.2. Лектор обязан уважительно относиться к курсантам."}
}
local vzvodNamesImGui = {} 

-- Переменная ImGui для хранения индекса выбранного взвода (с 0)
local selectedVzvod = 1

-- Хранилище строк для всех взводов: структура будет вида [1] = {строки ВМТО}, [2] = {строки СВСС} и т.д.
local vzvodLinesTable = {}
local currentTab = 1 -- Текущая страница (1 - Устав, 2 - ФП)
local maxTabs = 3    -- Всего страниц в справочнике

-- Флаги состояний для авто получения материалов
local isWorking = false       -- Запущен ли автоматический мониторинг
local isAutoRequest = false   -- Был ли диалог запрошен скриптом автоматически
local lastUpdate = 0 -- Переменная времени
local needFirstGwa = false

local bombTryType = nil
local bombTryTimer = 0

local allowedSkins = {
    [61] = true,  -- Офицер
    [73] = true,  -- Офицер в берете
	[179] = true,  -- Усатый
    [191] = true, -- Женский скин
    [285] = true, -- Спецотряд (SWAT)
    [287] = true, -- Рядовой (основной скин)
    [309] = true  -- Женский армейский скин
}
-- Переменные для склада
local lva_ammo = 0
local lspd_ammo = 0
local sfpd_ammo = 0
local lvpd_ammo = 0
local fbi_ammo  = 0
local sfa_ammo = 0

-- авто взятие оружия
local progress = {0, 0, 0, 0, 0, 0}
local currentChange = "NONE"
local currentStatus = "IDLE"
local lastWeaponTake = 0

encoding.default = "CP1251"
local utoday = os.date('%d.%m')


--====================================================================================================

local defaultsettings = {
	main = {
		Tag 				= "",
		Name 				= "",
		RankName 		= "",
		RankNum			= 0,
		PostName 		= "",
		USBclist		= "0",
		ULogin			= "",
		Sex				= 1,
		USpawnId			= 2079,
	},
	settings = {
		AutoClist 	= true,
		AutoColor 	= true,
		AutoTag 		= true,
		AutoRP 			= true,
		Autologin		= false,
		Barracks		= false,
		Form			= false,
		Uspawn			= false,
		Uhud			= false,
		Uformahud		= false,
		Uskladhud			= false,
		PosX				= 1000,
		PosY				= 600,
		PosformaX			= 1000,
		PosformaY			= 600,
		PosskladX			= 1000,
		PosskladY			= 600,
		skladtime			= 360000,
		radiocolor			= "8d8dff"
	}
}

function AddTologs(type, text)
	createDirectory(getWorkingDirectory().."//LOGI//"..type)
	local path = getWorkingDirectory().."//LOGI//"..type.."//"
	local f = io.open(path..os.date("%d.%m.txt"), "a")
	if not f then return end
	f:write(text.."\n")
	f:flush()
	f:close()
end

local pInfo = {
	Tag 			= "",
	Name 			= "",
	RankName 		= "",
	RankNum			= 0,
	PostName 		= "",
	USBclist 		= "0",
	ULogin			= "",
	Sex				= 1,
	USpawnId			= 2079,
	AutoClist 		= true,
	AutoColor 		= true,
	AutoTag 			= true,
	AutoRP 				= true,
	Autologin			= false,
	Barracks		= false,
	Form			= false,
	Uspawn 			= false,
	Uhud			= true,
	Uformahud		= false,
	Uskladhud		= false,
	PosX			= 1000,
	PosY			= 600,
	PosformaX		= 1000,
	PosformaY		= 600,
	PosskladX		= 1000,
	PosskladY		= 600,
	skladtime		= 360000,
	radiocolor			= "8d8dff",
	SilientMembers = false,
	MainColor = "{f29746}",
	USBCOlor = 0x444444,
	DopColor1 = "{b22222}",
	DopColor2 = "",
	Members = {},
	HisRank = {},
	Forma = {},
}

local help = [[
U - меню скрипта
2+3 - меню взаимодействия
ПКМ + Z на человека - быстрое связывание
/stels - стелс режим (включен по деффолту,докладов не будет)
При выключенном стелсе будет доклад о маршруте,о выезде(заезде) фуры,а при нажатии кнопки 1 будет --->
доклад о разгрузке
/sunv - уволить с добавлением в ЛОГИ (пустое значение - нарушение устава; сж(sj) - по собственному желанию)
CTRL + numpad 4 - рация с тэгом
1 после разгрузки фуры - доклад о разгрузке (должен быть выключен /stels)
/sos - СОС в рацию на твой квадрат


]]


local mainIni = configuration.load({
    settings =
    {
      Deagle = 2,
      Shotgun = 0,
      MP5 = 0,
      M4A1 = 2,
      Rifle = 2,
      HealArmour = 1
    }
  }, 'USB/takeweapons.ini')
  
local items = {
    {"{f29746}[1]{FFFFFF} - Desert Eagle", mainIni.settings.Deagle, 0},
    {"{f29746}[2]{FFFFFF} - Shotgun", mainIni.settings.Shotgun, 1},
    {"{f29746}[3]{FFFFFF} - MP5", mainIni.settings.MP5, 2},
    {"{f29746}[4]{FFFFFF} - M4A1", mainIni.settings.M4A1, 3},
    {"{f29746}[5]{FFFFFF} - Rifle", mainIni.settings.Rifle, 4},
    {"{f29746}[6]{FFFFFF} - Аптечка и бронежилет", mainIni.settings.HealArmour, 5}
}

local byrank = {
	[0]	= "Хер с горы",
    [1] = "Рядовой",
    [2] = "Ефрейтор",
    [3] = "Мл.Сержант",
    [4] = "Сержант",
    [5] = "Ст.Сержант",
    [6] = "Старшина",
    [7] = "Прапорщик",
    [8] = "Мл.Лейтенант",
    [9] = "Лейтенант",
    [10] = "Ст.Лейтенант",
    [11] = "Капитан",
    [12] = "Майор",
    [13] = "Подполковник",
    [14] = "Полковник",
    [15] = "Генерал" 
}

local bycolor = {
	[0] = "Выключен",
	[1] = "Зелёный",
	[2] = "Светло-зелёный",
	[3] = "Ярко-зелёный",
	[4] = "Бирюзовый",
	[5] = "Жёлто-зелёный",
	[6] = "Тёмно-зелёный",
	[7] = "Серо-зелёный",
	[8] = "Красный",
	[9] = "Ярко-красный",
	[10] = "Оранжевый",
	[11] = "Коричневый",
	[12] = "Тёмно-красный",
	[13] = "Серо-красный",
	[14] = "Жёлто-оранжевый",
	[15] = "Малиновый",
	[16] = "Розовый",
	[17] = "Синий",
	[18] = "Голубой",
	[19] = "Синяя сталь",
	[20] = "Сине-зелёный",
	[21] = "Тёмно-синий",
	[22] = "Фиолетовый",
	[23] = "Индиго",
	[24] = "Серо-синий",
	[25] = "Жёлтый",
	[26] = "Кукурузный",
	[27] = "Золотой",
	[28] = "Старое золото",
	[29] = "Оливковый",
	[30] = "Серый",
	[31] = "Серебро",
	[32] = "Чёрный",
	[33] = "Белый"
}

local reasons = {
    [0] = 'потеря связи/краш',
    [1] = '/q',
    [2] = 'кикнул сервер/забанил'
}

local acolor = {"ffffff", "089401", "56fb4e", "49e789", "2a9170", "9ed201", "279b1e", "51964d", "ff0606", "ff6600", "f45000", "be8a01", "b30000", "954f4f", "e7961d", "e6284e", "ff9db6", "110ce7", "0cd7e7", "139bec", "2c9197", "114d71", "8813e7", "b313e7", "758c9d", "ffde24", "ffee8a", "ddb201", "dda701", "b0b000", "868484", "b8b6b6", "333333", "fafafa"}
local cnames = {"[0] Выключен", "[1] Зелёный", "[2] Светло-зелёный", "[3] Ярко-зелёный", "[4] Бирюзовый", "[5] Жёлто-зелёный", "[6] Тёмно-зелёный", "[7] Серо-зелёный", "[8] Красный", "[9] Ярко-красный", "[10] Оранжевый", "[11] Коричневый", "[12] Тёмно-красный", "[13] Серо-красный", "[14] Жёлто-оранжевый", "[15] Малиновый", "[16] Розовый", "[17] Синий", "[18] Голубой", "[19] Синяя сталь", "[20] Сине-зелёный", "[21] Тёмно-синий", "[22] Фиолетовый", "[23] Индиго", "[24] Серо-синий", "[25] Жёлтый", "[26] Кукурузный", "[27] Золотой", "[28] Старое золото", "[29] Оливковый", "[30] Серый", "[31] Серебро", "[32] Чёрный", "[33] Белый"}

local pColor, pName = {}, {}

local curRang, silience = nil, nil

local usb_dialog = {}

function refreshDialog()
	usb_dialog = {
		{
			title = "{f29746}[1]{FFFFFF} - Вызвать на плац",
			onclick = function()
				sampShowDialog(9999, "{f29746}Вызвать на плац", "{b6b6b6}Введи ID игрока, которого вызываешь на плац:", "ОК", "Закрыть", 1)
				while sampIsDialogActive() do wait(0) end
				local result, button, item, input = sampHasDialogRespond(9999)
				if result and button == 1 then
					local playerId = tonumber(input)
					if not playerId or playerId ~= math.floor(playerId) or not sampIsPlayerConnected(playerId) then sampShowDialog(9999, "{f29746}Ошибка", "{FFFFFF}Игрока с таким ID {b22222}не существует на сервере{FFFFFF} или {b22222}введено пустое значение.", "ОК", _, 0)
					else sampSendChat("/r ["..pInfo.Tag.."] "..sampGetPlayerNickname(playerId):gsub("_", " ")..",на плац. У вас 1 минута на прибытие.") end
				end
			end
		},
		{
			title = "{f29746}[2]{FFFFFF} - Спросить местоположение",
			onclick = function()
				sampShowDialog(9999, "{f29746}Спросить местоположение", "{b6b6b6}Введи ID игрока, у которого спрашиваешь местоположение:", "ОК", "Закрыть", 1)
				while sampIsDialogActive() do wait(0) end
				local result, button, item, input = sampHasDialogRespond(9999)
				if result and button == 1 then
					local playerId = tonumber(input)
					if not playerId or playerId ~= math.floor(playerId) or not sampIsPlayerConnected(playerId) then sampShowDialog(9999, "{f29746}Ошибка", "{FFFFFF}Игрока с таким ID {b22222}не существует на сервере{FFFFFF} или {b22222}введено пустое значение.", "ОК", _, 0)
					else sampSendChat("/r ["..pInfo.Tag.."] "..sampGetPlayerNickname(playerId):gsub("_", " ")..", назовите ваше местоположение. У вас 1 минута на ответ.") end
				end
			end
		},
		{
			title = "{f29746}[3]{FFFFFF} - Выдать наряд",
			onclick = function()
				sampShowDialog(9999, "{f29746}Выдать наряд", "{b6b6b6}Введи ID игрока, количество кругов и статью устава.\n\n{008000}Например: 658, 20, нарушение устава.", "ОК", "Закрыть", 1)
				while sampIsDialogActive() do wait(0) end
				local result, button, item, input = sampHasDialogRespond(9999)
				if result and button == 1 then
					if not input or input == "" then
						sampShowDialog(9999, "{f29746}Ошибка", "{FFFFFF}Неверно введены аргументы.{b22222}ID, кол-во кругов, причина наряда{FFFFFF} .", "ОК", _, 0)
					else
						local arguments = split(input, ",")
						if arguments[1] and arguments[2] and arguments[3] then
							arguments[1] = arguments[1]:gsub(" ", "")
							arguments[2] = arguments[2]:gsub(" ", "")
							arguments[3] = arguments[3]:match("^%s*(.-)%s*$")
							local playerId = tonumber(arguments[1])
							local rounds = tonumber(arguments[2])
							if not playerId or playerId ~= math.floor(playerId) or not sampIsPlayerConnected(playerId) then
								sampShowDialog(9999, "{f29746}Ошибка", "{FFFFFF}Игрока с таким ID {b22222}не существует на сервере{FFFFFF} или {b22222}введено пустое значение.", "ОК", _, 0)
							elseif not rounds or rounds < 1 or rounds ~= math.floor(rounds) or arguments[3] == "" then
								sampShowDialog(9999, "{f29746}Ошибка", "{FFFFFF}Неверно указано количество кругов или причина наряда.", "ОК", _, 0)
							else
								if rounds == 1 then kolvokrug = "круга" else kolvokrug = "кругов" end
								sampSendChat("/b /r ["..pInfo.Tag.."] "..sampGetPlayerNickname(playerId):gsub("_", " ").." получает наряд в виде "..rounds.." "..kolvokrug.." вокруг части за нарушение статьи "..arguments[3].." устава армии ЛВ.")
							end
						else sampShowDialog(9999, "{f29746}Ошибка", "{FFFFFF}Неверно введены аргументы.{b22222}ID, кол-во кругов, причина наряда{FFFFFF} .", "ОК", _, 0)
						end
					end
				end
			end
		},
		{
			title = "{f29746}[3]{FFFFFF} - Выдать наряд [тест таблицы]",
			onclick = function()
				lua_thread.create(function()
				sampShowDialog(9999, "{f29746}Выдать наряд", "{b6b6b6}Введи ID игрока.", "ОК", "Закрыть", 1)
				while sampIsDialogActive() do wait(0) end
				local result, button, item, input = sampHasDialogRespond(9999)
				if result and button == 1 then
					if input ~= "" and sampIsPlayerConnected(input) then
					sampShowDialog(9999, "{f29746}Выдать наряд", "{f29746}[1]{FFFFFF} - Нарушение устава\n{f29746}[2]{FFFFFF} - Прыжки по части\n{f29746}[3]{FFFFFF} - Доклад\n{f29746}[4]{FFFFFF} - Передать повязку", "ОК", "Закрыть", 2)
					while sampIsDialogActive(9999) do wait(100) end -- ждёт пока вы ответите на диалог
					local _, button, list, _ = sampHasDialogRespond(9999) -- получаем ответ на диалог
						if button == 1 then -- Если кнопка 1-я("Выбрать") тогда...
							if list == 0 then
							sampSendChat("/b /r ["..pInfo.Tag.."] "..sampGetPlayerNickname(input):gsub("_", " ").." получает наряд в количестве двух кругов вокруг части за ...")
							wait(1500)
							sampSendChat("/b /r ["..pInfo.Tag.."] ... нарушение пункта 3.5 устава Армии ЛВ, а именно прыжки по части.")
							end
								if list == 1 then
								sampSendChat("/b /r ["..pInfo.Tag.."] "..sampGetPlayerNickname(input):gsub("_", " ").." получает наряд в количестве трех кругов за прыжки по территории части.")
								end
							end
							else
							sampShowDialog(9999, "{f29746}Ошибка", "{FFFFFF}Игрока с таким ID {b22222}не существует на сервере{FFFFFF} или {b22222}введено пустое значение.", "ОК", _, 0)
						end
					end
				end)
			end
		},
		{
			title = "{f29746}[4]{FFFFFF} - Отыгровки",
			submenu = {
				title = "{f29746}Отыгровки",
				{
					title = "{f29746}[1]{FFFFFF} - Спросить документы",
					onclick = function()
					sampSendChat("Здравия желаю, "..pInfo.RankName.." "..myname..", могу увидеть Ваши документы?")
					end
				},
				{
					title = "{f29746}[2]{FFFFFF} - Показать удостоверение",
					onclick = function()
						sampSendChat("/me "..(isSex() and "достал" or "достала").." из кармана удостоверение УСБ и "..(isSex() and "раскрыл" or "раскрыла").." его")
						wait(1500)
						sampSendChat("/do В удостоверении: "..pInfo.RankName.." "..pInfo.Name.." - "..pInfo.PostName..".")
						wait(1500)
						sampSendChat("/me "..(isSex() and "закрыл" or "закрыла").." удостоверение и "..(isSex() and "убрал" or "убрала").." в карман")
					end
				},
								{
					title = "{f29746}[3]{FFFFFF} - Обезвредить бомбу",
					submenu = {
						title = "{f29746}Обезвредить бомбу",
						{
							title = "{f29746}[1]{FFFFFF} - Бомба с часовым механизмом",
							onclick = function()
								sampSendChat("/me "..(isSex() and "достал" or "достала").." саперный набор")
								wait(1500)
								sampSendChat("/me "..(isSex() and "открыл" or "открыла").." саперный набор")
								wait(1500)
								sampSendChat("/me "..(isSex() and "осмотрел" or "осмотрела").." взрывное устройство")
								wait(1500)
								sampSendChat("/do "..(isSex() and "Определил" or "Определила").." тип взрывного устройства. Бомба с часовым механизмом.")
								wait(1500)
								sampSendChat("/do "..(isSex() and "Увидел" or "Увидела").." три провода выходящих с механизма.")
								wait(1500)
								sampSendChat("/me "..(isSex() and "достал" or "достала").." нож из саперного набора")
								wait(1500)
								sampSendChat("/me аккуратно "..(isSex() and "зачистил" or "зачистила").." первый провод")
								wait(1500)
								bombTryType = 1
								bombTryTimer = os.clock()
								sampSendChat("/try "..(isSex() and "достал" or "достала").." отвертку с индикатором и "..(isSex() and "прислонил" or "прислонила").." край отвертки к оголённому проводу")
							end
						},
						{
							title = "{f29746}[2]{FFFFFF} - Бомба с дистанционным управлением",
							onclick = function()
								sampSendChat("/me "..(isSex() and "достал" or "достала").." саперный набор")
								wait(1500)
								sampSendChat("/me "..(isSex() and "открыл" or "открыла").." саперный набор")
								wait(1500)
								sampSendChat("/me "..(isSex() and "осмотрел" or "осмотрела").." взрывное устройство")
								wait(1500)
								sampSendChat("/do "..(isSex() and "Определил" or "Определила").." тип взрывного устройства. Бомба с дистанционным управлением.")
								wait(1500)
								sampSendChat("/do "..(isSex() and "Увидел" or "Увидела").." два шурупа на блоке с механизмом.")
								wait(1500)
								sampSendChat("/me "..(isSex() and "достал" or "достала").." отвертку из саперного набора")
								wait(1500)
								sampSendChat("/me аккуратно выкручивает шуруп")
								wait(1500)
								sampSendChat("/me "..(isSex() and "отодвинул" or "отодвинула").." крышку блока и "..(isSex() and "увидел" or "увидела").." антенну")
								wait(1500)
								sampSendChat("/do "..(isSex() and "Увидел" or "Увидела").." красный мигающий индикатор.")
								wait(1500)
								sampSendChat("/me "..(isSex() and "просмотрел" or "просмотрела").." путь микросхемы от антенны к детонатору")
								wait(1500)
								sampSendChat("/me "..(isSex() and "увидел" or "увидела").." два провода")
								wait(1500)
								bombTryType = 2
								bombTryTimer = os.clock()
								sampSendChat("/try "..(isSex() and "перерезал" or "перерезала").." первый провод. Индикатор перестал мигать.")
							end
						},
						{
							title = "{f29746}[3]{FFFFFF} - Бомба с активационным кодом",
							onclick = function()
								sampSendChat("/me "..(isSex() and "достал" or "достала").." саперный набор")
								wait(1500)
								sampSendChat("/me "..(isSex() and "открыл" or "открыла").." саперный набор")
								wait(1500)
								sampSendChat("/me "..(isSex() and "осмотрел" or "осмотрела").." взрывное устройство")
								wait(1500)
								sampSendChat("/do "..(isSex() and "Определил" or "Определила").." тип взрывного устройства. Бомба с активационным кодом.")
								wait(1500)
								sampSendChat("/me "..(isSex() and "достал" or "достала").." из саперного набора прибор для подбора кода")
								wait(1500)
								sampSendChat("/me "..(isSex() and "подключил" or "подключила").." прибор к бомбе")
								wait(1500)
								sampSendChat("/do На приборе высветилось: Ожидание получения пароля.")
								wait(5000)
								sampSendChat("/do На приборе высветилось: Пароль 5326.")
								wait(1500)
								bombTryType = 3
								bombTryTimer = os.clock()
								sampSendChat("/try "..(isSex() and "ввёл" or "ввела").." полученный пароль. Экран бомбы выключился")
							end
						},
					}
				},
												{
					title = "{f29746}[4]{FFFFFF} - Первая медицинская помощь",
					submenu = {
						title = "{f29746}Первая медицинская помощь",
						{
							title = "{f29746}[1]{FFFFFF} - Пулевое ранение (жгут и повязка)",
							onclick = function()
								sampSendChat("/me "..(isSex() and "снял" or "сняла").." с пояса тактическую аптечку и "..(isSex() and "открыл" or "открыла").." её")
								wait(1500)
								sampSendChat("/me "..(isSex() and "надел" or "надела").." стерильные медицинские перчатки")
								wait(1500)
								sampSendChat("/me "..(isSex() and "осмотрел" or "осмотрела").." ранение и "..(isSex() and "наложил" or "наложила").." кровоостанавливающий жгут выше раны")
								wait(1500)
								sampSendChat("/me "..(isSex() and "достал" or "достала").." гемостатический бинт и плотно "..(isSex() and "затампонировал" or "затампонировала").." рану")
								wait(1500)
								sampSendChat("/me "..(isSex() and "наложил" or "наложила").." давящую повязку и "..(isSex() and "зафиксировал" or "зафиксировала").." время наложения жгута")
								wait(1500)
								sampSendChat("/do Кровотечение остановлено, состояние пострадавшего стабилизировано.")
							end
						},
						{
							title = "{f29746}[2]{FFFFFF} - Перелом конечности (наложение шины)",
							onclick = function()
								sampSendChat("/me "..(isSex() and "достал" or "достала").." из тактической аптечки обезболивающее и шприц-тюбик")
								wait(1500)
								sampSendChat("/me "..(isSex() and "ввёл" or "ввела").." обезболивающее пострадавшему")
								wait(1500)
								sampSendChat("/me "..(isSex() and "достал" or "достала").." складную транспортную шину и бинты")
								wait(1500)
								sampSendChat("/me аккуратно "..(isSex() and "зафиксировал" or "зафиксировала").." повреждённую конечность в неподвижном положении")
								wait(1500)
								sampSendChat("/me плотно "..(isSex() and "примотал" or "примотала").." шину эластичным бинтом")
								wait(1500)
								sampSendChat("/do Конечность надёжно зафиксирована.")
							end
						},
						{
							title = "{f29746}[3]{FFFFFF} - Потеря сознания (нашатырь и пульс)",
							onclick = function()
								sampSendChat("/me "..(isSex() and "присел" or "присела").." рядом с пострадавшим и "..(isSex() and "проверил" or "проверила").." пульс на сонной артерии")
								wait(1500)
								sampSendChat("/do Пульс прощупывается, дыхание поверхностное.")
								wait(1500)
								sampSendChat("/me "..(isSex() and "расстегнул" or "расстегнула").." воротник пострадавшего для притока свежего воздуха")
								wait(1500)
								sampSendChat("/me "..(isSex() and "достал" or "достала").." из аптечки ампулу аммиака и ватный тампон")
								wait(1500)
								sampSendChat("/me "..(isSex() and "смочил" or "смочила").." тампон и аккуратно "..(isSex() and "поднёс" or "поднесла").." к носу пострадавшего")
								wait(1500)
								sampSendChat("/do Пострадавший начал приходить в сознание.")
							end
						},
						{
							title = "{f29746}[4]{FFFFFF} - Осколочное ранение / ожог",
							onclick = function()
								sampSendChat("/me "..(isSex() and "открыл" or "открыла").." тактическую аптечку и "..(isSex() and "достал" or "достала").." антисептик с противоожоговой повязкой")
								wait(1500)
								sampSendChat("/me аккуратно "..(isSex() and "обработал" or "обработала").." края раны антисептическим раствором")
								wait(1500)
								sampSendChat("/me "..(isSex() and "наложил" or "наложила").." стерильную гидрогелевую повязку на поражённый участок")
								wait(1500)
								sampSendChat("/me "..(isSex() and "зафиксировал" or "зафиксировала").." повязку трубчатым бинтом")
								wait(1500)
								sampSendChat("/do Рана защищена от инфекции.")
							end
						},
						{
							title = "{f29746}[5]{FFFFFF} - Сердечно-лёгочная реанимация (СЛР)",
							onclick = function()
								sampSendChat("/me "..(isSex() and "опустился" or "опустилась").." на колени рядом с пострадавшим и "..(isSex() and "проверил" or "проверила").." пульс на сонной артерии")
								wait(1500)
								sampSendChat("/do Пульс и дыхание отсутствуют.")
								wait(1500)
								sampSendChat("/me "..(isSex() and "запрокинул" or "запрокинула").." голову пострадавшего и "..(isSex() and "очистил" or "очистила").." дыхательные пути")
								wait(1500)
								sampSendChat("/me "..(isSex() and "скрестил" or "скрестила").." ладони на грудной клетке и "..(isSex() and "начал" or "начала").." непрямой массаж сердца")
								wait(1500)
								sampSendChat("/me "..(isSex() and "сделал" or "сделала").." 30 надавливаний на грудину и 2 искусственных вдоха")
								wait(1500)
								bombTryType = 4
								bombTryTimer = os.clock()
								sampSendChat("/try повторно "..(isSex() and "проверил" or "проверила").." пульс на сонной артерии пострадавшего")
							end
						},
						{
							title = "{f29746}[6]{FFFFFF} - Контузия после взрыва",
							onclick = function()
								sampSendChat("/me "..(isSex() and "уложил" or "уложила").." пострадавшего на спину и "..(isSex() and "осмотрел" or "осмотрела").." ушные раковины на наличие крови")
								wait(1500)
								sampSendChat("/me "..(isSex() and "проверил" or "проверила").." реакцию зрачков пострадавшего на свет фонариком")
								wait(1500)
								sampSendChat("/do Зрачки сужаются, пострадавший дезориентирован.")
								wait(1500)
								sampSendChat("/me "..(isSex() and "достал" or "достала").." из тактической аптечки ампулу обезболивающего и противорвотного")
								wait(1500)
								sampSendChat("/me "..(isSex() and "ввёл" or "ввела").." препарат внутримышечно и "..(isSex() and "обеспечил" or "обеспечила").." пострадавшему полный покой")
								wait(1500)
								sampSendChat("/do Состояние пострадавшего стабильно.")
							end
						},
						{
							title = "{f29746}[7]{FFFFFF} - Отравление газом / дымом",
							onclick = function()
								sampSendChat("/me "..(isSex() and "достал" or "достала").." из аптечки физраствор и стерильные салфетки")
								wait(1500)
								sampSendChat("/me обильно "..(isSex() and "промыл" or "промыла").." глаза и слизистые пострадавшего физраствором")
								wait(1500)
								sampSendChat("/me "..(isSex() and "дал" or "дала").." пострадавшему выпить чистой воды и "..(isSex() and "проконтролировал" or "проконтролировала").." дыхание")
								wait(1500)
								sampSendChat("/do Дыхание выровнялось, раздражение слизистых уменьшилось.")
							end
						},
						{
							title = "{f29746}[8]{FFFFFF} - Вывих / растяжение связок",
							onclick = function()
								sampSendChat("/me "..(isSex() and "осмотрел" or "осмотрела").." повреждённый сустав и "..(isSex() and "достал" or "достала").." из аптечки гипотермический пакет")
								wait(1500)
								sampSendChat("/me "..(isSex() and "сжал" or "сжала").." пакет, активировав охлаждение, и "..(isSex() and "приложил" or "приложила").." к месту травмы")
								wait(1500)
								sampSendChat("/me "..(isSex() and "достал" or "достала").." эластичный бинт и "..(isSex() and "наложил" or "наложила").." тугую фиксирующую повязку на сустав")
								wait(1500)
								sampSendChat("/do Сустав зафиксирован, отёк локализован.")
							end
						},
						{
							title = "{f29746}[9]{FFFFFF} - Тепловой удар / обезвоживание",
							onclick = function()
								sampSendChat("/me "..(isSex() and "Снял" or "Сняла").." с пострадавшего тяжёлое снаряжение")
								wait(1500)
								sampSendChat("/me "..(isSex() and "расстегнул" or "расстегнула").." воротник формы и "..(isSex() and "приложил" or "приложила").." влажную салфетку ко лбу и шее")
								wait(1500)
								sampSendChat("/me "..(isSex() and "достал" or "достала").." флягу с водой и "..(isSex() and "дал" or "дала").." пострадавшему попить мелкими глотками")
								wait(1500)
								sampSendChat("/do Температура тела начала снижаться, самочувствие стабилизируется.")
							end
						},
					}
				},
				{
					title = "{f29746}[4]{FFFFFF} - Надеть противогаз",
					onclick = function()
						sampSendChat("/me "..(isSex() and "достал" or "достала").." из сумки противогаз и быстро "..(isSex() and "надел" or "надела").." его")
						wait(1200)
						sampSendChat("/do На лице противогаз.")
					end
				}
			}
		},
{
    title = "{f29746}[5]{FFFFFF} - Проверить казино",
    onclick = function()
        -- Запускаем код в отдельном независимом потоке, чтобы wait(0) не вешал игру
        lua_thread.create(function()
                local founded = ""
                pInfo.SilientMembers = true
                
                -- Очищаем таблицу перед запросом
                pInfo.Members = {}
				pInfo.HisRank = {}
				pInfo.Forma = {}
                
                -- Запрашиваем список у сервера
                sampSendChat("/members")
                
                -- БЕЗОПАСНОЕ ОЖИДАНИЕ С ТАЙМАУТОМ (максимум 2000 мс / 2 секунды)
                local timeout = 0
                while pInfo.SilientMembers and timeout < 2000 do 
                    wait(0) 
                    timeout = timeout + 10 -- Увеличиваем счетчик времени (приблизительно 10мс за кадр)
                end
                
                -- Если время вышло, а сервер список так и не дал (значит, мы не во фракции)
                if pInfo.SilientMembers then
                    pInfo.SilientMembers = false -- Сбрасываем флаг, чтобы не ломать другие функции
                    return -- Мгновенно выходим из функции, предотвращая краш
                end
                
                -- Если список успешно пришел, перебираем игроков в зоне стрима
                for k, val in pairs(pInfo.Members) do
                    local stream, h = sampGetCharHandleBySampPlayerId(val)
                    if stream then 
                        local playerRank  = (pInfo.HisRank and pInfo.HisRank[val]) or "-"
                        local playerForma = (pInfo.Forma and pInfo.Forma[val]) or "-"
                        local playerNick  = sampGetPlayerNickname(val) or "Unknown"
                        
                        founded = founded.."\n"..val.."\t"..playerNick.."\t"..playerRank.."\t"..playerForma 
                    end
                end
                
                -- ПРОВЕРКА: Если никто не найден в зоне стрима (строка осталась пустой)
                if founded == "" then
                    sampAddChatMessage("[USB]: {FFFFFF}Никого тут нет {f29746}:(", 0x444444)
                    return -- Выходим из потока, диалог не откроется
                end
                
                -- Если игроки есть, показываем диалог
                sampShowDialog(9999, "{f29746}Игроки в зоне", "ID\tИмя\tРанг\tФорма"..founded, "OK", _, 5)
        end)
    end
},
		{
			title = "{f29746}[6]{FFFFFF} - Слежка за клистами",
			submenu = {
				title = "{f29746}Слежка за клистами",
			{
					title = "{f29746}[1]{FFFFFF} - Добавить игрока в слежку",
					onclick = function()
						sampShowDialog(9999, "{f29746}Добавить айди в слежку", "{b6b6b6}Введи айди, который хочешь добавить в список слежки:", "ОК", "Закрыть", 1)
						while sampIsDialogActive() do wait(0) end
						local result, button, item, input = sampHasDialogRespond(9999)
						if result and button == 1 then
						local id = tonumber(input)
						if not id or not sampIsPlayerConnected(id) then
						sampShowDialog(9999, "{f29746}Ошибка", "{FFFFFF}Игрока с таким ID {b22222}не существует на сервере{FFFFFF} или {b22222}введено пустое значение.", "ОК", _, 0)
						else
						local hex = bit.tohex(sampGetPlayerColor(id), 6)
						local nick = sampGetPlayerNickname(id)
						sampAddChatMessage("[USB]: {FFFFFF}Игрок {"..hex.."}"..nick.." ["..id.."]{FFFFFF} добавлен в слежку! Начальный цвет - "..getClistName(hex), 0x444444)
						pColor[id] = hex
						pName[id] = nick
						end
					end
				end
				},
				{
					title = "{f29746}[2]{FFFFFF} - Добавить ранг в слежку",
					onclick = function()
						sampShowDialog(9999, "{f29746}Добавить ранг в слежку", "{b6b6b6}Введи ранг, который хочешь добавить в список слежки:", "ОК", "Закрыть", 1)
						while sampIsDialogActive() do wait(0) end
						local result, button, item, input = sampHasDialogRespond(9999)
						if result and button == 1 then
						rank = input
						if tonumber(rank) == nil then sampAddChatMessage("[USB]: {FFFFFF}Неверно введен ранг. Используй значение от 1 до 15.", 0x444444) return false end
						if tonumber(rank) < 1 or tonumber(rank) > 15 then sampAddChatMessage("[USB]: {FFFFFF}Неверно введен ранг. Используй значение от 1 до 15.", 0x444444) return false
						else
						silience = true
						curRang = rank
						sampSendChat("/members")
						sampAddChatMessage("[USB]: {FFFFFF}Ранг {f29746}"..byrank[tonumber(curRang)].." {FFFFFF}добавлен в слежку.", 0x444444)
						local timeout = 0
						while silience and timeout < 2000 do
							wait(10)
							timeout = timeout + 10
						end
						silience = false
						end
					end
				end
				},
				{
					title = "{f29746}[3]{FFFFFF} - Список слежки",
					onclick = function()
						local sortedIds = {}
						for k, val in pairs(pColor) do
							if val ~= nil then
								table.insert(sortedIds, tonumber(k))
							end
						end
						table.sort(sortedIds)

						local lines = {}
						for _, id in ipairs(sortedIds) do
							local val = pColor[id] or pColor[tostring(id)]
							if val and (id == myid or sampIsPlayerConnected(id)) then
								local nick = pName[id] or pName[tostring(id)] or sampGetPlayerNickname(id)
								table.insert(lines, "{"..val.."}["..id.."] "..nick.."{BFBFBF} - "..getClistName(val))
							end
						end

						sampShowDialog(9999, "{f29746}Список слежки", table.concat(lines, "\n"), "OK", _, 0)
					end
				},


				{
					title = "{f29746}[4]{FFFFFF} - Очистить список слежки",
					onclick = function()
					for k, val in pairs(pColor) do pColor[k] = nil end
					for k, val in pairs(pName) do pName [k] = nil end
					sampAddChatMessage("[USB]: {FFFFFF}Список слежки очищен.", 0x444444)
					end
				}
			}
		},
		{
			title = "{f29746}[7]{FFFFFF} - Дополнительно",
								submenu = {
				title = "{f29746}Дополнительные функции",
				{
					title = "{f29746}[1]{FFFFFF} - Запросить эвакуацию",
					onclick = function()
						sampSendChat("/r ["..pInfo.Tag.."] Запрашиваю эвакуацию в квадрат "..getSectorInfo())
					end
				},
						{
					title = "{f29746}[2]{FFFFFF} - Вывезти бойца",
					onclick = function()
				sampShowDialog(9999, "{f29746}Вывезти бойца", "{b6b6b6}Введи ID игрока, которого хочешь вывезти", "ОК", "Закрыть", 1)
				while sampIsDialogActive() do wait(0) end
				local result, button, item, input = sampHasDialogRespond(9999)
				if result and button == 1 then
					local pid = tonumber(input)
					if not pid or pid ~= math.floor(pid) or not sampIsPlayerConnected(pid) then sampShowDialog(9999, "{f29746}Ошибка", "{FFFFFF}Игрока с таким ID {b22222}не существует на сервере{FFFFFF} или {b22222}введено пустое значение.", "ОК", _, 0)
					else sampSendChat("/r ["..pInfo.Tag.."] Вывез бойца "..sampGetPlayerNickname(input):gsub("_", " ").." в город. Не теряйте.") end
				end
			end
				},
				{
				title = "{f29746}[3]{FFFFFF} - Расценки нарядов",
								submenu = {
				title = "{f29746}Расценки нарядов",
				{
					title = "{f29746}[1]{FFFFFF} - ",
					onclick = function()
					end
				},
				{
					title = "{f29746}[2]{FFFFFF} - ",
					onclick = function()
					end
				},
				{
					title = "{f29746}[3]{FFFFFF} - ",
					onclick = function()
					end
				},
				{
					title = "{f29746}[4]{FFFFFF} - ",
					onclick = function()
					end
				},
				{
					title = "{f29746}[5]{FFFFFF} - ",
					onclick = function()
					end
				},
				}
				},
			}
		},
		{
			title = "{f29746}[8]{FFFFFF} - Настройка скрипта",
								submenu = {
				title = "{f29746}Настройка скрипта",
				{
					title = "{f29746}[1]{FFFFFF} - Должность [{f29746}"..pInfo.PostName.."{FFFFFF}]",
					  onclick = function()
                sampShowDialog(9999, "{f29746}Установить должность", "{b6b6b6}Введи должность {CC0002}(без скобок){b6b6b6}:", "ОК", "Закрыть", 1)
                while sampIsDialogActive() do wait(0) end
                local result, button, item, input = sampHasDialogRespond(9999)
                if result and button == 1 then
                  pInfo.PostName = input
				  savecfg()
                  refreshDialog()
				  sampAddChatMessage("[USB]: {FFFFFF}Новая должность - {f29746}"..pInfo.PostName.."{FFFFFF}.", 0x444444)
                end
              end
				},
				{
					title = "{f29746}[2]{FFFFFF} - Тэг [{f29746}"..pInfo.Tag.."{FFFFFF}]",
					onclick = function()
                sampShowDialog(9999, "{f29746}Установить тэг", "{b6b6b6}Введи тэг {CC0002}(без скобок){b6b6b6}:", "ОК", "Закрыть", 1)
                while sampIsDialogActive() do wait(0) end
                local result, button, item, input = sampHasDialogRespond(9999)
                if result and button == 1 then
                  pInfo.Tag = input
				  savecfg()
                  refreshDialog()
				   sampAddChatMessage("[USB]: {FFFFFF}Новый тэг - {f29746}"..pInfo.Tag.."{FFFFFF}.", 0x444444)
                end
              end
				},		
				{
				title = "{f29746}[3]{FFFFFF} - Автоклист [" .. (tonumber(pInfo.USBclist) == 0 and "{ff7a7a}Выключено{FFFFFF}]" or ("{f29746}" .. pInfo.USBclist .. "{FFFFFF}] {" .. acolor[tonumber(pInfo.USBclist + 1)] .. "}(" .. bycolor[tonumber(pInfo.USBclist)] .. ")")),
				onclick = function()
                sampShowDialog(9999, "{f29746}Установить клист", "{b6b6b6}Введи номер клиста:", "ОК", "Закрыть", 1)
                while sampIsDialogActive() do wait(0) end
                local result, button, item, input = sampHasDialogRespond(9999)
                if result and button == 1 then
				if  not tonumber(input) or input == nil or tonumber(input) < 0 or tonumber(input) > 33 then sampShowDialog(9999, "{f29746}Ошибка", "{FFFFFF}Неверно указан{b22222} аргумент {FFFFFF}или {b22222}введено пустое значение.", "ОК", _, 0)
				else
                  pInfo.USBclist = input
				  uclist = input
				  savecfg()
                  refreshDialog()
					sampAddChatMessage("[USB]: {FFFFFF}Новый клист - {"..acolor[tonumber(uclist+1)].."}"..uclist.."{FFFFFF}.", 0x444444)
					end
                end
              end
				},
				{
					title = "{f29746}[4]{FFFFFF} - Автовзятие оружия",
					onclick = function()
					    showSettings()
						end
				},
				{
					title = "{f29746}[5]{FFFFFF} - Автологин ["..(pInfo.Autologin and "{9aff6b}Включено{FFFFFF}" or "{ff7a7a}Выключено{FFFFFF}").."]",
													submenu = {
				title = "{f29746}Автологин",
				{
					title = "{f29746}[1]{FFFFFF} - Активация",
					onclick = function()
						-- Переключаем состояние (true -> false / false -> true)
						pInfo.Autologin = not pInfo.Autologin 
						savecfg()
						refreshDialog()
						if pInfo.Autologin then
							sampAddChatMessage("[USB]: {FFFFFF}Автологин {008000}включен{FFFFFF}.", 0x444444)
							else
							sampAddChatMessage("[USB]: {FFFFFF}Автологин {cc0000}выключен{FFFFFF}.", 0x444444)
						end
					end
				},
				{
					title = "{f29746}[2]{FFFFFF} - Пароль",
					onclick = function()
					sampShowDialog(9999, "{f29746}Установить пароль", "{b6b6b6}Введи пароль:", "ОК", "Закрыть", 3)
                while sampIsDialogActive() do wait(0) end
                local result, button, item, input = sampHasDialogRespond(9999)
					if result and button == 1 then
						if input == "" or input == " " then sampShowDialog(99999, "{f29746}Ошибка", "{FFFFFF}Неверно указан{b22222} аргумент {FFFFFF}или {b22222}введено пустое значение.", "ОК", _, 0)
						else
						pInfo.ULogin = input
						sampAddChatMessage("[USB]: {FFFFFF}Пароль установлен{FFFFFF}. Он будет зашифрован.", 0x444444)
						savecfg()
						end
					end
				end
				},
				}
				},
								{
				title = "{f29746}[6]{FFFFFF} - Выбрать место спавна ["..getSpawnName().."{FFFFFF}]",
								submenu = {
				title = "{f29746}Место спавна",
				{
					title = "{f29746}[0]{FFFFFF} - Активация ["..(pInfo.Uspawn and "{9aff6b}Включено{FFFFFF}" or "{ff7a7a}Выключено{FFFFFF}").."]",
					onclick = function()
						-- Переключаем состояние (true -> false / false -> true)
						pInfo.Uspawn = not pInfo.Uspawn
						savecfg()
						refreshDialog()
						if pInfo.Uspawn then
							sampAddChatMessage("[USB]: {FFFFFF}Автовыбор спавна {008000}включен{FFFFFF}.", 0x444444)
						else
							sampAddChatMessage("[USB]: {FFFFFF}Автовыбор спавна {cc0000}выключен{FFFFFF}.", 0x444444)
						end
					end
				},
				{
					title = "{f29746}[1]{FFFFFF} - Последнее место выхода",
					onclick = function()
					sampAddChatMessage("[USB]: {FFFFFF}Место спавна при заходе в игру изменено на {f29746}Последнее место выхода.", 0x444444)
					pInfo.USpawnId = 2076
					savecfg()
					refreshDialog()
					end
				},
				{
					title = "{f29746}[2]{FFFFFF} - Дом",
					onclick = function()
					sampAddChatMessage("[USB]: {FFFFFF}Место спавна при заходе в игру изменено на {f29746}Дом.", 0x444444)
					pInfo.USpawnId = 2072
					savecfg()
					refreshDialog()
					end
				},
				{
					title = "{f29746}[3]{FFFFFF} - Семейный дом",
					onclick = function()
					sampAddChatMessage("[USB]: {FFFFFF}Место спавна при заходе в игру изменено на {f29746}Семейный дом.", 0x444444)
					pInfo.USpawnId = 2074
					savecfg()
					refreshDialog()
					end
				},
				{
					title = "{f29746}[4]{FFFFFF} - Обычный спавн",
					onclick = function()
					sampAddChatMessage("[USB]: {FFFFFF}Место спавна при заходе в игру изменено на {f29746}Обычный спавн.", 0x444444)
					pInfo.USpawnId = 2078
					savecfg()
					refreshDialog()
					end
				},
				{
					title = "{f29746}[5]{FFFFFF} - ДНК",
					onclick = function()
					sampAddChatMessage("[USB]: {FFFFFF}Место спавна при заходе в игру изменено на {f29746}ДНК.", 0x444444)
					pInfo.USpawnId = 2080
					savecfg()
					refreshDialog()
					end
				},
				{
					title = "{f29746}[6]{FFFFFF} - Яхта",
					onclick = function()
					sampAddChatMessage("[USB]: {FFFFFF}Место спавна при заходе в игру изменено на {f29746}Яхту.", 0x444444)
					pInfo.USpawnId = 2082
					savecfg()
					refreshDialog()
					end
				},
				}
				},
								{
				title = "{f29746}[7]{FFFFFF} - Выбрать пол игрока ["..(isSex() and "{5b92e5}Мужской{FFFFFF}" or "{ff7a7a}Женский{FFFFFF}").."]",
								submenu = {
				title = "{f29746}Биологический пол",
				{
					title = "{f29746}[1]{FFFFFF} - Мужской",
					onclick = function()
					pInfo.Sex = 1
					savecfg()
					sampAddChatMessage("[USB]: {FFFFFF}Выбран {5b92e5}мужской {FFFFFF}пол.", 0x444444)
					refreshDialog()
					end
				},
				{
					title = "{f29746}[2]{FFFFFF} - Женский",
					onclick = function()
					pInfo.Sex = 2
					savecfg()
					sampAddChatMessage("[USB]: {FFFFFF}Выбран {ff7a7a}женский {FFFFFF}пол.", 0x444444)
					refreshDialog()
					end
				},
				}
				},
				{
				title = "{f29746}[8]{FFFFFF} - Настройка инфобаров",
				submenu = {
				title = "{f29746}Настройка инфобаров",
				{
					title = "{f29746}[1]{FFFFFF} - Инфобар игрока ["..(pInfo.Uhud and "{9aff6b}Включено{FFFFFF}" or "{ff7a7a}Выключено{FFFFFF}").."]",
					onclick = function()
						-- Переключаем состояние (true -> false / false -> true)
						pInfo.Uhud = not pInfo.Uhud 
						savecfg()
						refreshDialog()
						if pInfo.Uhud then
							sampAddChatMessage("[USB]: {FFFFFF}Инфобар {008000}включен{FFFFFF}. Введи {f29746}/barpos {FFFFFF}для изменения его позиции.", 0x444444)
						else
							sampAddChatMessage("[USB]: {FFFFFF}Инфобар {cc0000}выключен{FFFFFF}.", 0x444444)
						end
					end
				},
				{
					title = "{f29746}[2]{FFFFFF} - Инфобар воров материалов ["..(pInfo.Uformahud and "{9aff6b}Включено{FFFFFF}" or "{ff7a7a}Выключено{FFFFFF}").."]",
					onclick = function()
						-- Переключаем состояние (true -> false / false -> true)
						pInfo.Uformahud = not pInfo.Uformahud
						savecfg()
						refreshDialog()
						if pInfo.Uformahud then
							sampAddChatMessage("[USB]: {FFFFFF}Инфобар {008000}включен{FFFFFF}. Введи {f29746}/infopos {FFFFFF}для изменения его позиции.", 0x444444)
						else
							sampAddChatMessage("[USB]: {FFFFFF}Инфобар {cc0000}выключен{FFFFFF}.", 0x444444)
						end
					end
				},
								{
				title = "{f29746}[3]{FFFFFF} - Мониторинг складов ["..(pInfo.Uskladhud and "{9aff6b}Включено{FFFFFF}" or "{ff7a7a}Выключено{FFFFFF}").."]",
								submenu = {
				title = "{f29746}Инфобар складов",
				{
					title = "{f29746}[1]{FFFFFF} - Активация",
					onclick = function()
						-- Переключаем состояние (true -> false / false -> true)
						pInfo.Uskladhud = not pInfo.Uskladhud
						savecfg()
						refreshDialog()
						if pInfo.Uskladhud then
							sampAddChatMessage("[USB]: {FFFFFF}Инфобар {008000}включен{FFFFFF}. Введи {f29746}/skladpos {FFFFFF}для изменения его позиции.", 0x444444)
						else
							sampAddChatMessage("[USB]: {FFFFFF}Инфобар {cc0000}выключен{FFFFFF}.", 0x444444)
						end
					end
				},
				{
					title = "{f29746}[2]{FFFFFF} - Время обновления мониторинга",
					onclick = function()
					sampShowDialog(9999, "{f29746}Введи время обновления", "{b6b6b6}Время в секундах:", "ОК", "Закрыть", 1)
                while sampIsDialogActive() do wait(0) end
                local result, button, item, input = sampHasDialogRespond(9999)
					if result and button == 1 then
						local sec = tonumber(input)
						if not sec or sec < 5 then 
							sampShowDialog(99999, "{f29746}Ошибка", "{FFFFFF}Введи корректное число секунд (минимум {b22222}5{FFFFFF}).", "ОК", _, 0)
						else
							sampAddChatMessage("[USB]: {FFFFFF}Время обновления изменено на {f29746}"..sec.." {FFFFFF}секунд.", 0x444444)
							pInfo.skladtime = sec * 1000
							savecfg()
						end
					end
					end
				},
				}
				},
			}
		},
				{
				title = "{f29746}[9]{FFFFFF} - Цвет сообщений в рации",
								submenu = {
				title = "{f29746}Цвет сообщений в рации",
				{
				title = "{f29746}[1]{FFFFFF} - Цвет сообщений в рации",
								submenu = {
				title = "{f29746}Цвет сообщений в рации",
				{
					title = "{f29746}[1]{FFFFFF} - Белый",
					onclick = function()
					pInfo.radiocolor = "FFFFFF"
					sampAddChatMessage("[USB]: {FFFFFF}Цвет сообщений в рации изменен. Пример - {"..pInfo.radiocolor.."}Привет!", 0x444444)
					savecfg()
					end
				},
				{
					title = "{f29746}[2]{FFFFFF} - Красный",
					onclick = function()
					pInfo.radiocolor = "cc0000"
					sampAddChatMessage("[USB]: {FFFFFF}Цвет сообщений в рации изменен. Пример - {"..pInfo.radiocolor.."}Привет!", 0x444444)
					savecfg()
					end
				},
				{
					title = "{f29746}[3]{FFFFFF} - Жёлтый",
					onclick = function()
					pInfo.radiocolor = "ffd966"
					sampAddChatMessage("[USB]: {FFFFFF}Цвет сообщений в рации изменен. Пример - {"..pInfo.radiocolor.."}Привет!", 0x444444)
					savecfg()
					end
				},
				{
					title = "{f29746}[4]{FFFFFF} - Стандартный",
					onclick = function()
					pInfo.radiocolor = "8d8dff"
					sampAddChatMessage("[USB]: {FFFFFF}Цвет сообщений в рации изменен. Пример - {"..pInfo.radiocolor.."}Привет!", 0x444444)
					savecfg()
					end
				},
				{
					title = "{f29746}[5]{FFFFFF} - Твой цвет",
					onclick = function()
																sampShowDialog(9999, "{f29746}Изменить цвет рации", "{b6b6b6}Введи HEX-код цвета (6 символов):", "ОК", "Закрыть", 1)
						while sampIsDialogActive() do wait(0) end
						local result, button, item, input = sampHasDialogRespond(9999)
						if result and button == 1 then
							local colorradio = tostring(input or ""):match("^%x%x%x%x%x%x$")
							if not colorradio then
								pInfo.radiocolor = "8d8dff"
								sampAddChatMessage("[USB]: {FFFFFF}Неверный HEX-код. Установлен цвет {"..pInfo.radiocolor.."}по умолчанию{FFFFFF}.", 0x444444)
							else
								pInfo.radiocolor = colorradio:upper()
								sampAddChatMessage("[USB]: {FFFFFF}Цвет сообщений в рации изменен. Пример - {"..pInfo.radiocolor.."}Привет!", 0x444444)
							end
							savecfg()
						end
					end
				},
				}
				},
				{
					title = "{f29746}[2]{FFFFFF} - Цвет сообщений в департаменте",
					onclick = function()
					sampAddChatMessage("[USB]: {FFFFFF}Выбран {ff00ff}женский {FFFFFF}пол.", 0x444444)
					end
				},
				}
				},
				{
					title = "{f29746}[10]{FFFFFF} - Обновить статистку [разраб]",
					onclick = function()
					lua_thread.create(function()
						checkstats = true
						sampSendChat("/stats")
						refreshDialog()
						wait(1000)
						checkstats = false
						end)
						sampAddChatMessage("[USB]: {FFFFFF}Статистика обновлена.", 0x444444)
						end
				},		
					}
				},
		{		
			title = "{f29746}[9]{FFFFFF} - Помощь, команды и другое",
			onclick = function()
			sampShowDialog(23713131, "{f29746}Информация по скрипту", help, "{ffffff}Закрыть", "", 0)
			end
		},
		{		
			title = "{f29746}[10]{FFFFFF} - Связь с разработчиком [{f29746}VK{FFFFFF}]",
			onclick = function()
			os.execute("explorer https://vk.com/ierihon1488")
			end
		}
	}
end

local clistLookup = {}
for k, val in ipairs(acolor) do
    clistLookup[val:lower()] = "{" .. val .. "}" .. cnames[k]
end

function applyRebornStyle()
    imgui.SwitchContext()
    local style = imgui.GetStyle()
    local colors = style.Colors
    local clr = imgui.Col
    local ImVec4 = imgui.ImVec4

    -- Скругления и отступы (совместимо с MoonLoader ImGui)
    style.WindowRounding = 6.0
    style.ChildWindowRounding = 4.0
    style.FrameRounding = 4.0
    style.ScrollbarRounding = 4.0
    style.GrabRounding = 4.0
    style.WindowPadding = imgui.ImVec2(10, 8)
    style.ItemSpacing = imgui.ImVec2(8, 5)

    -- Палитра Reborn (Полупрозрачный графит + Оранжевый #f29746)
    colors[clr.Text]                  = ImVec4(1.00, 1.00, 1.00, 1.00)
    colors[clr.TextDisabled]          = ImVec4(0.50, 0.50, 0.50, 1.00)
    colors[clr.WindowBg]              = ImVec4(0.06, 0.06, 0.06, 0.94)
    colors[clr.ChildWindowBg]         = ImVec4(0.00, 0.00, 0.00, 0.00)
    colors[clr.PopupBg]               = ImVec4(0.08, 0.08, 0.08, 0.80)
    colors[clr.Border]                = ImVec4(0.95, 0.59, 0.27, 0.45)
    colors[clr.BorderShadow]          = ImVec4(0.00, 0.00, 0.00, 0.00)
    colors[clr.FrameBg]               = ImVec4(0.16, 0.16, 0.16, 0.80)
    colors[clr.FrameBgHovered]        = ImVec4(0.95, 0.59, 0.27, 0.25)
    colors[clr.FrameBgActive]         = ImVec4(0.95, 0.59, 0.27, 0.45)
    colors[clr.TitleBg]               = ImVec4(0.08, 0.08, 0.08, 0.95)
    colors[clr.TitleBgActive]         = ImVec4(0.12, 0.12, 0.12, 0.95)
    colors[clr.TitleBgCollapsed]      = ImVec4(0.08, 0.08, 0.08, 0.75)
    colors[clr.ScrollbarBg]           = ImVec4(0.05, 0.05, 0.05, 0.60)
    colors[clr.ScrollbarGrab]         = ImVec4(0.95, 0.59, 0.27, 0.45)
    colors[clr.ScrollbarGrabHovered]  = ImVec4(0.95, 0.59, 0.27, 0.75)
    colors[clr.ScrollbarGrabActive]   = ImVec4(0.95, 0.59, 0.27, 1.00)
    colors[clr.CheckMark]             = ImVec4(0.95, 0.59, 0.27, 1.00)
    colors[clr.SliderGrab]            = ImVec4(0.95, 0.59, 0.27, 0.75)
    colors[clr.SliderGrabActive]      = ImVec4(0.95, 0.59, 0.27, 1.00)
    colors[clr.Button]                = ImVec4(0.95, 0.59, 0.27, 0.20)
    colors[clr.ButtonHovered]         = ImVec4(0.95, 0.59, 0.27, 0.50)
    colors[clr.ButtonActive]          = ImVec4(0.95, 0.59, 0.27, 0.80)
    colors[clr.Header]                = ImVec4(0.95, 0.59, 0.27, 0.30)
    colors[clr.HeaderHovered]         = ImVec4(0.95, 0.59, 0.27, 0.55)
    colors[clr.HeaderActive]          = ImVec4(0.95, 0.59, 0.27, 0.80)
    colors[clr.Separator]             = ImVec4(0.95, 0.59, 0.27, 0.35)
    colors[clr.TextSelectedBg]        = ImVec4(0.95, 0.59, 0.27, 0.35)
end

-- 1. Обработка горячих клавиш (Z, X, Space, M, P, U)
local function handleHotkeys()
    local chatActive = sampIsChatInputActive()
    local dialogActive = sampIsDialogActive()

    -- Обновление складов (Z)
    if wasKeyPressed(VK_Z) and not chatActive and not dialogActive and allowedSkins[getCharModel(PLAYER_PED)] then
        sampAddChatMessage("[USB]: {FFFFFF}Состояние складов обновлено.", 0x444444)
        isAutoRequest = true 
        sampSendChat("/gwa")
        lastUpdate = os.clock() * 1000
    end

    -- Меню выбора маршрута колонны в Barracks (X)
    local carcheck = isCharInAnyCar(PLAYER_PED) and isCharInModel(PLAYER_PED, 433)
    if isKeyJustPressed(VK_X) and carcheck and not chatActive and not dialogActive then
        sampShowDialog(34178, "{f29746}Выбор маршрута колонны", dialogText, "Выбрать", "Закрыть", 2)
    end

    -- Сохранение позиции худа или авто-тэг в рацию (SPACE)
    if isKeyJustPressed(VK_SPACE) then
        if changetextpos or changeformapos or changeskladpos then
            changetextpos = false
            changeformapos = false
            changeskladpos = false
            sampToggleCursor(false)
            savecfg()
            sampAddChatMessage("[USB]: {FFFFFF}Позиция сохранена.", 0x444444)
        elseif chatActive and sampGetChatInputText() == "/r " then
            sampSetChatInputText("/r ["..pInfo.Tag.."] ")
        end
    end

    -- Метка на обнаруженный сектор (M)
    if not dialogActive and not isPauseMenuActive() and not chatActive and isKeyJustPressed(VK_M) then
        if coordX ~= nil and coordY ~= nil then
            if (os.clock() - (pInfo.lastSectorDetectTime or 0)) <= 5.0 then
                placeWaypoint(coordX, coordY, 0)
                targetX, targetY = coordX, coordY
                targetKvadX, targetKvadY = kvadX, kvadY
                sampAddChatMessage("[USB]: {FFFFFF}Установлена метка на {f29746}"..kvadY.."-"..kvadX.."{FFFFFF}.", 0x444444)
            end
            coordX, coordY = nil, nil
            lastDetectedLog = ""
        end
    end


    -- Открытие/закрытие справочника (P)
    if isKeyJustPressed(VK_P) and not chatActive and not dialogActive and not isSampfuncsConsoleActive() then
        ustav_window.v = not ustav_window.v
        if ustav_window.v then
            lua_thread.create(function()
                loadUstavFromFile()
                loadFPFromFile()    
                loadAllVzvotsFiles()
            end)
        elseif not changetextpos and not changeformapos and not changeskladpos then
            sampToggleCursor(false)
        end
    end

    -- Главное меню скрипта (U)
    if testCheat("U") then 
        submenus_show(usb_dialog, "{444444}USB Tools | {f29746}Reborn") 
    end
end

-- 2. Обработка ответов на локальные диалоги (Маршрут колонны и Автовзятие оружия)
local function handleDialogs()
    -- Ответ диалога выбора маршрута (34178)
    local result, button, listboxId, input = sampHasDialogRespond(34178)
    if result and button == 1 then
        if listboxId >= 0 and listboxId <= 3 then
            sampSendChat("/r ["..pInfo.Tag.."] Колонна выезжает по маршруту 500-"..(listboxId + 1)..".")
            lua_thread.create(function()
                wait(1000) 
                sampSendChat("/carm") 
                local targetLine = listboxId + 2 
                local timeout = 0
                while sampGetCurrentDialogId() ~= 9653 do
                    wait(25)
                    timeout = timeout + 1
                    if timeout > 120 then return end
                end
                wait(50) 
                sampSendDialogResponse(9653, 1, targetLine, "")
                sampCloseCurrentDialogWithButton(0) 
            end)
        elseif listboxId == 4 then
            sampSendChat("/r ["..pInfo.Tag.."] Запрашиваю сопровождение в РФК.")
        end
    end

    -- Ответ диалога настройки автовзятия оружия (39331)
    local resWep1, btnWep1, listWep1 = sampHasDialogRespond(39331)	
    if resWep1 and btnWep1 == 1 and not wasKeyPressed(VK_ESCAPE) and items[listWep1 + 1] then
        currentChange = listWep1 + 1
        sampShowDialog(39332, "{f29746}Введи значение", "{FFFFFF}Сколько раз брать?", "Изменить", "Закрыть", 1)
    end

    -- Ответ диалога ввода количества оружия (39332)
    local resWep2, btnWep2, _, inputWep2 = sampHasDialogRespond(39332)	
    if resWep2 and btnWep2 == 1 and not wasKeyPressed(VK_ESCAPE) then
        local numVal = tonumber(inputWep2)
        if numVal and numVal >= 0 then  
            items[currentChange][2] = numVal
            saveIni()
            showSettings()
        else 
            sampShowDialog(39332, "{f29746}Автовзятие оружия", "{ff7a7a}Значение должно быть {ff3030}больше или равно 0\n{FFFFFF}Сколько раз брать {05b0fa}" .. items[currentChange][1] .. "{FFFFFF}?", "Изменить", "Закрыть", 1)
        end
    end
end

-- 3. Перетаскивание инфобаров мышкой
local function updateHudDragging()
    if changetextpos then
        sampToggleCursor(true)
        pInfo.PosX, pInfo.PosY = getCursorPos()
    end
    if changeformapos then
        sampToggleCursor(true)
        pInfo.PosformaX, pInfo.PosformaY = getCursorPos()
    end
    if changeskladpos then
        sampToggleCursor(true)
        pInfo.PosskladX, pInfo.PosskladY = getCursorPos()
    end
end

-- 4. Контроль видимости окон ImGui
local function updateWindowsVisibility()
    first_window.v  = (pInfo.Uhud == true)
    second_window.v = (pInfo.Uformahud == true)
    third_window.v  = (pInfo.Uskladhud == true and allowedSkins[getCharModel(PLAYER_PED)] == true)
    imgui.Process   = first_window.v or second_window.v or third_window.v or ustav_window.v
end



function getClistName(hex)
    return clistLookup[hex:lower()] or "неизвестный"
end

function main()
	while not isSampAvailable() do wait(0) end
	if not doesFileExist('moonloader/config/USB/takeweapons.ini') then configuration.save(mainIni, 'USB/takeweapons.ini') end
	local cfg = configuration.load(nil, 'USB/config.ini')
	if cfg ~= nil then
		pInfo.Tag 				= cfg.main.Tag
		pInfo.Name			 	= cfg.main.Name
		pInfo.RankName	 	= cfg.main.RankName
		pInfo.RankNum		= cfg.main.RankNum or 0
		pInfo.PostName 		= cfg.main.PostName
		pInfo.USBclist		= cfg.main.USBclist
		pInfo.ULogin		= decryptPassword(cfg.main.ULogin)-- Расшифровываем при чтении в память
		pInfo.Sex			= cfg.main.Sex
		pInfo.USpawnId		= cfg.main.USpawnId
		pInfo.AutoClist 	= cfg.settings.AutoClist
		pInfo.AutoColor 	= cfg.settings.AutoColor
		pInfo.AutoTag 		= cfg.settings.AutoTag
		pInfo.AutoRP 			= cfg.settings.AutoRP
		pInfo.Autologin 			= cfg.settings.Autologin
		pInfo.Barracks 			= cfg.settings.Barracks
		pInfo.Form			= cfg.settings.Form
		pInfo.Uspawn		= cfg.settings.Uspawn
		pInfo.Uhud			= cfg.settings.Uhud
		pInfo.Uformahud		= cfg.settings.Uformahud
		pInfo.Uskladhud		= cfg.settings.Uskladhud
		pInfo.PosX			= cfg.settings.PosX
		pInfo.PosY			= cfg.settings.PosY
		pInfo.PosformaX			= cfg.settings.PosformaX
		pInfo.PosformaY			= cfg.settings.PosformaY
		pInfo.PosskladX			= cfg.settings.PosskladX
		pInfo.PosskladY			= cfg.settings.PosskladY
		pInfo.skladtime			= cfg.settings.skladtime
		pInfo.radiocolor		= cfg.settings.radiocolor
		print("{008600}[USB]:{FFFFFF} Конфигурация загружена.")
	else
		configuration.save(defaultsettings, 'USB/config.ini')
		print("{008600}[USB]:{FFFFFF} Конфигурация не найден, создана новая.")
	end
	applyRebornStyle()
        local servers = {
	"185.169.134.67:7777";
	"45.136.204.56:7777"
	}
    serverip, serverport = sampGetCurrentServerAddress()
    ipport = ""..serverip..":"..serverport

    for i, val in ipairs(servers) do
        if val == ipport then
            server = i
        end
    end
    if server then
        	sampAddChatMessage("[USB]: {FFFFFF}Скрипт успешно загружен. Помощь - {f29746}/uhelp{FFFFFF}.", 0x444444) 
    else
         sampAddChatMessage("[USB]: {FFFFFF}К сожалению, данный скрипт недоступен для работы на данном сервере.", 0x444444)
            sampAddChatMessage("[USB]: {FFFFFF}Свяжитесь с разработчиком, если хотите уточнить возможность решения данной проблемы.", 0x444444)
            thisScript():unload()
            return 
end
		while not sampIsLocalPlayerSpawned() do wait(100) end
	_, myid = sampGetPlayerIdByCharHandle(PLAYER_PED)
	myname = sampGetPlayerNickname(myid):gsub("_", " ")
	mysurename = myname:match("%s(.+)") or myname
	pInfo.Name = myname
	savecfg()
	--Получение статистики
    lua_thread.create(function()
        wait(2000) -- Даем игре 2 секунды спокойно прогрузиться после спавна
        checkstats = true
        sampSendChat("/stats")
        refreshDialog()
        
        -- УМНОЕ ОЖИДАНИЕ С ТАЙМАУТОМ (максимум ждем 4 секунды)
        local timeout = 0
        while checkstats and timeout < 4000 do
            wait(50)
            timeout = timeout + 50
        end
        
        -- Если за 4 секунды диалог так и не пришел (например, сервер проигнорировал команду), 
        -- принудительно сбрасываем флаг, чтобы не ломать следующие проверки
        checkstats = false
    end)
	if pInfo.PostName == "" or pInfo.Tag == "" then sampAddChatMessage("[USB]: {CC0002}!!! {FFFFFF}Не забудь настроить скрипт. Главное меню > пункт 8. {CC0002}!!!", 0x444444) end
	if pInfo.PosX == 1000 then sampAddChatMessage("[USB]: {FFFFFF}Введи {f29746}/barpos {FFFFFF}, чтобы изменить положение инфобара.", 0x444444) end
	if pInfo.USBclist == "" then pInfo.USBclist = "0" end
	refreshDialog()
	sampRegisterChatCommand("track", function(id)
		if id == nil or id:gsub("%s+", "") == "" then return true end

		if id == "clear" or id == "сдуфк" then
			for k in pairs(tracks) do 
				if points[k] then deleteCheckpoint(points[k]) end
				if marker[k] then removeBlip(marker[k]) end
				if not pColor[k] then pName[k] = nil end
			end
			tracks, points, marker = {}, {}, {}
			sampAddChatMessage("[USB]: {FFFFFF}Список трэкинга полностью очищен.", 0x444444)
			return true
		end

		local playerId = tonumber(id)
		if playerId and sampIsPlayerConnected(playerId) then
			local nick = sampGetPlayerNickname(playerId)
			tracks[playerId] = true
			pName[playerId] = nick
			sampAddChatMessage("[USB]: {FFFFFF}Игрок {f29746}" .. nick .. " [" .. playerId .. "] {FFFFFF}добавлен в трэкинг.", 0x444444)
		end
	end)
	sampRegisterChatCommand("update", cmdUpdate)
	sampRegisterChatCommand("rap", raport)
	sampRegisterChatCommand("mst", showSupplyHistory)
		sampRegisterChatCommand("stels", function ()
        stels = not stels
		if stels then
		sampAddChatMessage("[USB]: {FFFFFF}Стелс режим {f29746}ВЫКЛЮЧЕН{FFFFFF}. Доклады работают.", 0x444444)
		else sampAddChatMessage("[USB]: {FFFFFF}Стелс режим {f29746}ВКЛЮЧЕН{FFFFFF}. Доклады не работают.", 0x444444)
		end
    end)
	sampRegisterChatCommand("sunv", function(args)
		if #args == 0 then 
			sampAddChatMessage("[USB]: {FFFFFF}Используй: {008800}/sunv [id] [причина].", 0x444444) 
			return false 
		end
		local params = split(args, " ")
		local pid = tonumber(params[1])  -- ПРЕОБРАЗУЕМ В ЧИСЛО
		if not pid or not sampIsPlayerConnected(pid) then 
			sampAddChatMessage("[USB]: {FFFFFF}Игрока с таким ID {b22222}не существует на сервере{FFFFFF}. Используй: {008800}/sunv [id] [причина].", 0x444444) 
			return false 
		end
		
		if params[2] == nil then 
			lua_thread.create(SUNV, pid, "нарушение устава")
		elseif params[2] == "сж" or params[2] == "sj" or params[2] == "псж" then 
			lua_thread.create(SUNV, pid, "по собственному желанию")
		else
			local reason = ""
			for k, val in ipairs(params) do  -- ipairs для порядка
				if k > 1 and #val ~= 0 then
					reason = reason.." "..val
				end
			end
			lua_thread.create(SUNV, pid, reason)
		end
		return false  -- Блокируем отправку на сервер
	end)
	sampRegisterChatCommand("sos", function ()
        sampSendChat("/r ["..pInfo.Tag.."] Нападение в секторе "..getSectorInfo().."!")
    end)
	sampRegisterChatCommand("uhelp", function()
	sampShowDialog(23713131, "{f29746}Информация по скрипту", help, "{ffffff}Закрыть", "", 0)
	end)
	sampRegisterChatCommand('barpos', function()
        if pInfo.Uhud then
            if not changetextpos then
                changetextpos = true
                sampAddChatMessage("[USB]: {FFFFFF}Нажми {f29746}SPACE {FFFFFF}для сохранения позиции.", 0x444444)
            end
        else
            sampAddChatMessage("[USB]: {FFFFFF}Сначала включи инфобар.", 0x444444)
        end
    end)
	sampRegisterChatCommand('infopos', function()
        if pInfo.Uformahud then
            if not changeformapos then
                changeformapos = true
                sampAddChatMessage("[USB]: {FFFFFF}Нажми {f29746}SPACE {FFFFFF}для сохранения позиции.", 0x444444)
            end
        else
            sampAddChatMessage("[USB]: {FFFFFF}Сначала включи инфобар.", 0x444444)
        end
    end)
	sampRegisterChatCommand('skladpos', function()
        if pInfo.Uskladhud then
            if not changeskladpos then
                changeskladpos = true
                sampAddChatMessage("[USB]: {FFFFFF}Нажми {f29746}SPACE {FFFFFF}для сохранения позиции.", 0x444444)
            end
        else
            sampAddChatMessage("[USB]: {FFFFFF}Сначала включи инфобар.", 0x444444)
        end
    end)
		mem.setint8(0xB7CEE4, 1) --beg
		mem.copy(0x4EB9A0, mem.strptr('\xC2\x04\x00'), 3, true) --radio
		writeMemory(0x4AA440, 4, 8386, true) --песок из под колес
	lua_thread.create(function()
	--===ФОНОВЫЙ ПОТОК 2 раза в сек===--
    while true do 
        wait(500) 
--1 Трэкинг игроков
for k, val in pairs(tracks) do
    if not sampIsPlayerConnected(k) then
        -- Полная очистка при выходе игрока с сервера
        if points[k] then deleteCheckpoint(points[k]) points[k] = nil end
        if marker[k] then removeBlip(marker[k]) marker[k] = nil end
        tracks[k] = nil
    else
        local result, ped = sampGetCharHandleBySampPlayerId(k)
        if result and doesCharExist(ped) then
            -- Игрок в зоне стрима — получаем его координаты
            local x, y, z = getCharCoordinates(ped)
            
            -- Обновляем 3D-чекпоинт под ногами
            if points[k] then deleteCheckpoint(points[k]) end
            points[k] = createCheckpoint(1, x, y, z, x, y, z, 2)
            
            -- Обновляем или создаем блип без удаления объекта
            if not marker[k] then
                marker[k] = addSpriteBlipForCoord(x, y, z, 55)
            else
                -- Правильный официальный натив MoonLoader для изменения координат блипа
                setBlipCoordinates(marker[k], x, y, z) 
            end
        else
            -- Игрок ушел из зоны стрима
            if points[k] then deleteCheckpoint(points[k]) points[k] = nil end
            -- Блип остается на карте на последней известной позиции
        end
    end
end
--2 Сброс метки при приближении к сектору
		if targetX ~= nil and targetY ~= nil then
    local cX, cY = getCharCoordinates(playerPed)
    local distance = getDistanceBetweenCoords2d(targetX, targetY, cX, cY)
    if distance < 70.0 then 
        placeWaypoint(0, 0, 0) 
        removeWaypoint()     
        targetX, targetY, targetKvadX, targetKvadY = nil, nil, nil, nil
    end
end
--3 Трэкинг клиста
        for k, val in pairs(pColor) do
            if sampIsPlayerConnected(k) then
                local currentHex = bit.tohex(sampGetPlayerColor(k), 6)
                if currentHex ~= val then
                    sampAddChatMessage("[USB]: {FFFFFF}"..pName[k].." ["..k.."] {FFFFFF}сменил клист на "..getClistName(currentHex).."{FFFFFF}.", 0x444444)
                    pColor[k] = currentHex
                end
            else
                local nick = pName[k] or "Неизвестно"
                sampAddChatMessage("[USB]: {FFFFFF}"..nick.." ["..k.."] {f29746}вышел из игры{FFFFFF}. Слежка остановлена.", 0x444444)
                pColor[k] = nil
                pName[k] = nil
            end


        end

--4 Склады
if tonn and stels then
    local isCharInTruck = isCharInModel(PLAYER_PED, 433)
    if isCharInTruck and allowedSkins[getCharModel(PLAYER_PED)] then
        local currentTonn = tonn
        local currentFrac = frac 
        tonn = nil
        frac = nil
        lua_thread.create(function()
            sampAddChatMessage("[USB]: {FFFFFF}Фура разгружена. Нажми {f29746}1{FFFFFF}, чтобы сделать доклад.", 0x444444)
            local startTime = os.clock()
            local pressed = false
            while os.clock() - startTime < 10.0 do
                wait(0)
                if isKeyJustPressed(VK_1) and not sampIsChatInputActive() and not sampIsDialogActive() then
                    local tencode = routeByFraction[currentFrac] or ""
                    sampSendChat("/r ["..pInfo.Tag.."] Разгрузился на складе "..currentFrac.." | Состояние - "..currentTonn.."т. | "..tencode)
                    pressed = true
                    break
                end
            end
            if not pressed then
                sampAddChatMessage("[USB]: {FFFFFF}Время на отправку доклада вышло.", 0x444444)
            end
        end)
    else
        -- Если условия по скину или машине не подошли, также очищаем, чтобы не флудило вхолостую
        tonn = nil
        frac = nil
    end
end
--5 проверка скина и первое получение складов
if isSampAvailable() and doesCharExist(PLAYER_PED) then
    local currentSkin = getCharModel(PLAYER_PED)
    
    if allowedSkins[currentSkin] then
        if not isWorking and sampIsLocalPlayerSpawned() and not isCharDead(PLAYER_PED) then
            isWorking = true
            needFirstGwa = true
            gwaRetryCount = 0
            lastUpdate = (os.clock() * 1000) + 5000 
        elseif isWorking and sampIsLocalPlayerSpawned() and not isCharDead(PLAYER_PED) then
            local currentTime = os.clock() * 1000

            if needFirstGwa then
                if currentTime >= lastUpdate then
                    -- Если предыдущий /gwa уже получил ответ (isAutoRequest стал false) после 1-й попытки — завершаем старт
                    if gwaRetryCount > 0 and not isAutoRequest then
                        needFirstGwa = false
                        lastUpdate = currentTime
                    elseif gwaRetryCount < 3 then
                        gwaRetryCount = gwaRetryCount + 1
                        isAutoRequest = true
                        sampSendChat("/gwa")
                        lastUpdate = currentTime + 3500 -- Ждем ответ 3.5 сек; если не пришел, повторим
                    else
                        -- После 3 неудачных попыток переходим в штатный режим
                        needFirstGwa = false
                        lastUpdate = currentTime
                    end
                end
            else
                local repeatInterval = tonumber(pInfo.skladtime) or 360000
                if currentTime - lastUpdate >= repeatInterval then
                    lastUpdate = currentTime
                    isAutoRequest = true 
                    sampSendChat("/gwa")
                end
            end
        end
    else
        if isWorking then 
            isWorking = false 
            needFirstGwa = false
            gwaRetryCount = 0
        end
    end
	end
	end
	end)
	--===БЕСКОНЕЧНЫЙ ПОТОК===--
	while true do
		wait(0)
		handleHotkeys()
		handleDialogs()
		updateHudDragging()
		updateWindowsVisibility()
	end
end

function loadUstavFromFile()
    ustavLines = {}
    local configPath = getWorkingDirectory() .. "\\config"
    local usbPath     = configPath .. "\\usb"
    local shpPath     = usbPath .. "\\shp" -- Новая папка shp
    local filePath    = shpPath .. "\\army_ustav.txt"
    
    if not doesDirectoryExist(configPath) then createDirectory(configPath) end
    if not doesDirectoryExist(usbPath) then createDirectory(usbPath) end
    if not doesDirectoryExist(shpPath) then createDirectory(shpPath) end
    
     local file = io.open(filePath, "r")
    if file then
        for line in file:lines() do
            -- line — это чистая строка ANSI (CP1251) из файла
            table.insert(ustavLines, {
                display = u8(line),       -- Готовая UTF-8 строка для ImGui (string)
                searchLower = rus_lower(line) -- Готовая строка для поиска в нижнем регистре (string)
            })
        end
        file:close()
    else
        file = io.open(filePath, "w")
        if file then
            file:write("Глава 1. Общие положения.\n1.1. Устав армии обязателен к исполнению всеми военнослужащими.\n1.2. Незнание устава не освобождает от ответственности.\nГлава 2. Обязанности.\n2.1. Военнослужащий обязан защищать базу.")
            file:close()
            loadUstavFromFile()
        end
    end
end

function events.onPlayerQuit(id, reason)
    local wasClist = pColor[id] ~= nil
    local wasTrack = tracks[id] ~= nil

    if wasClist or wasTrack then
        local nick = pName[id] or "Неизвестно"
        sampAddChatMessage("[USB]: {FFFFFF}"..nick.." ["..id.."] {f29746}вышел из игры{FFFFFF}. Слежка остановлена.", 0x444444)
        pName[id] = nil
    end

    if wasClist then
        pColor[id] = nil
    end

    if wasTrack then
        if points[id] then deleteCheckpoint(points[id]) points[id] = nil end
        if marker[id] then removeBlip(marker[id]) marker[id] = nil end
        tracks[id] = nil
    end
end



function onScriptTerminate(script, quitGame)
    if script == thisScript() then
        for k in pairs(tracks) do
            if points[k] then deleteCheckpoint(points[k]) end
            if marker[k] then removeBlip(marker[k]) end
        end
    end
end

function loadFPFromFile()
    fpLines = {}
    local configPath = getWorkingDirectory() .. "\\config"
    local usbPath     = configPath .. "\\usb"
    local shpPath     = usbPath .. "\\shp" -- Новая папка shp
    local filePath    = shpPath .. "\\fp.txt"
    
    if not doesDirectoryExist(configPath) then createDirectory(configPath) end
    if not doesDirectoryExist(usbPath) then createDirectory(usbPath) end
    if not doesDirectoryExist(shpPath) then createDirectory(shpPath) end
    
    local file = io.open(filePath, "r")
    if file then
        for line in file:lines() do
            table.insert(fpLines, u8(line))
        end
        file:close()
    else
        file = io.open(filePath, "w")
        if file then
            file:write("Раздел 1. Основные положения.\n" ..
                       "1.1. Федеральное Постановление обязательно для исполнения всеми сотрудниками гос. структур.\n" ..
                       "1.2. За нарушение ФП сотрудник может быть понижен или уволен.\n" ..
                       "Раздел 2. Запреты для сотрудников.\n" ..
                       "2.1. Сотрудникам запрещено использовать нецензурную брань при исполнении.\n" ..
                       "2.2. Сотрудникам запрещено применять огнестрельное оружие без веской причины.")
            file:close()
            loadFPFromFile()
        end
    end
end

function loadAllVzvotsFiles()
    local configPath = getWorkingDirectory() .. "\\config"
    local usbPath     = configPath .. "\\usb"
    local shpPath     = usbPath .. "\\shp"
    
    if not doesDirectoryExist(configPath) then createDirectory(configPath) end
    if not doesDirectoryExist(usbPath) then createDirectory(usbPath) end
    if not doesDirectoryExist(shpPath) then createDirectory(shpPath) end
    
    -- === ИСПРАВЛЕНИЕ: Гарантированно заполняем имена для Combo в UTF-8 при старте ===
    vzvodNamesImGui = {}
    for _, vzvod in ipairs(vzvodList) do
        table.insert(vzvodNamesImGui, u8(vzvod.name))
    end
    
    vzvodLinesTable = {}
    
    for i, vzvod in ipairs(vzvodList) do
        local filePath = shpPath .. "\\" .. vzvod.file
        local file = io.open(filePath, "r")
        
        if not file then
            file = io.open(filePath, "w")
            if file then file:close() end
            file = io.open(filePath, "r")
        end
        
        vzvodLinesTable[i] = {}
        if file then
            for line in file:lines() do
                if line:gsub("%s+", "") ~= "" then
                    table.insert(vzvodLinesTable[i], line)
                end
            end
            file:close()
        end
    end
end

-- 1. Основной инфобар (Ник, Звание, Департамент, Транспорт, Квадрат)
local function drawMainHud()
    if not first_window.v then return end

    local now = os.time()
    if now - lastTimeUpdate >= 1 then
        cachedTime = os.date('%H:%M')
        cachedSector = getSectorInfo()
        if myid and myid >= 0 then
            cachedMyColor = bit.tohex(sampGetPlayerColor(myid), 6)
        end
        lastTimeUpdate = now
    end

    local rankSuffix = (pInfo.RankNum and pInfo.RankNum > 0) and (" [" .. pInfo.RankNum .. "]") or ""
    local depDiff = os.clock() - (pInfo.lastDepTime or -100)
    local depStatus = (depDiff < 10.0) and string.format(" {ff7a7a}%.1f сек.   ", 10.0 - depDiff) or "{51964d} доступен "
	local carDiff = os.clock() - (pInfo.lastCarSpawnTime or -1000)
    local carStatus = (carDiff < 600.0) and string.format(" {ff7a7a}%02d:%02d мин.", math.floor(math.ceil(600.0 - carDiff) / 60), math.ceil(600.0 - carDiff) % 60) or "{51964d} доступен"
	local maskDiff = os.clock() - (pInfo.lastMaskOffTime or -1000)
    local maskStatus = pInfo.isMaskOn and "{f29746} надета" or ((maskDiff < 300.0) and string.format(" {ff7a7a}%02d:%02d мин.", math.floor(math.ceil(300.0 - maskDiff) / 60), math.ceil(300.0 - maskDiff) % 60) or "{51964d} доступна")
    imgui.SetNextWindowPos(imgui.ImVec2(pInfo.PosX, pInfo.PosY), imgui.Cond.Always)
    imgui.Begin('USB Tools | Reborn', first_window, imgui.WindowFlags.AlwaysAutoResize + imgui.WindowFlags.NoCollapse + imgui.WindowFlags.NoTitleBar + imgui.WindowFlags.NoMove)
    imgui.TextColoredRGB("{888888}Дата: "..utoday.." |    {444444}USB Tools | {f29746}Reborn{FFFFFF}    {888888}| Время: "..cachedTime.."")
    imgui.Separator()
    imgui.TextColoredRGB('{888888}Ник: {'..cachedMyColor..'}'..myname..' {f29746}['..myid..'] {888888}| Звание: {f29746}'..pInfo.RankName..rankSuffix)
    imgui.TextColoredRGB("{888888}Департамент: " .. depStatus .. " {FFFFFF} {888888}| Спавн т/с: " .. carStatus)

    if isCharInAnyCar(playerPed) then
        local vHandle = storeCarCharIsInNoSave(playerPed)
        if vHandle ~= lastVehicleHandle then
            lastVehicleHandle = vHandle
            local model = getCarModel(vHandle)
            cachedVehName = getGxtText(getNameOfVehicleModel(model))
            if cachedVehName == "" then cachedVehName = "Неизвестно" end
        end

        local lockStatus = getCarDoorLockStatus(vHandle)
        local colorPrefix = (lockStatus == 2) and "{ff7a7a}" or "{51964d}"
        local vHP = getCarHealth(vHandle)
        local speed = math.floor(getCarSpeed(vHandle))
        imgui.TextColoredRGB('{888888}Транспорт: '..colorPrefix..cachedVehName..'{888888} | ХП: {f29746}'..vHP..' {888888}| Скорость: {f29746}'..speed*2)
    else
        lastVehicleHandle = 0
        imgui.TextColoredRGB("{888888}Маска:" .. maskStatus)
    end
    imgui.TextColoredRGB("{888888}Квадрат: {f29746}"..cachedSector.."")
    imgui.End()
end

-- 2. Инфобар воров материалов и нарушителей
local function drawFormaHud()
    if not second_window.v then return end

    imgui.SetNextWindowPos(imgui.ImVec2(pInfo.PosformaX, pInfo.PosformaY), imgui.Cond.Always)
    imgui.Begin('forma', second_window, imgui.WindowFlags.AlwaysAutoResize + imgui.WindowFlags.NoCollapse + imgui.WindowFlags.NoTitleBar + imgui.WindowFlags.NoMove)
    imgui.TextColoredRGB("{FFFFFF}Бандиты:{f29746} "..banditCounter.." {FF0000}| {FFFFFF}Военные без армора:{f29746} "..armyCounter.."")
    imgui.End()
end

-- 3. Мониторинг складов организаций
local function drawSkladHud()
    if not third_window.v then return end
    imgui.SetNextWindowPos(imgui.ImVec2(pInfo.PosskladX, pInfo.PosskladY), imgui.Cond.Always)
    imgui.Begin('sklad', third_window, imgui.WindowFlags.AlwaysAutoResize + imgui.WindowFlags.NoCollapse + imgui.WindowFlags.NoTitleBar + imgui.WindowFlags.NoMove)
    local titleText = u8('Состояние складов')
    local titleColor = (not stels) and imgui.ImVec4(1.0, 0.35, 0.35, 1.0) or imgui.ImVec4(1.0, 1.0, 1.0, 1.0)
    imgui.SetCursorPosX((imgui.GetWindowWidth() - imgui.CalcTextSize(titleText).x) / 2)
    imgui.TextColored(titleColor, titleText)
    imgui.Separator()
    imgui.TextColoredRGB(string.format("{FFFFFF}[ГС] LVa:{f29746} %.0f {FFFFFF}/ {f29746}300", lva_ammo / 1000))
    imgui.TextColoredRGB(string.format("{FFFFFF}[1] LSPD:{f29746} %.0f {FFFFFF}/ {f29746}200", lspd_ammo / 1000))
    imgui.TextColoredRGB(string.format("{FFFFFF}[2] SFPD:{f29746} %.0f {FFFFFF}/ {f29746}200", sfpd_ammo / 1000))
    imgui.TextColoredRGB(string.format("{FFFFFF}[3] LVPD:{f29746} %.0f {FFFFFF}/ {f29746}200", lvpd_ammo / 1000))
    imgui.TextColoredRGB(string.format("{FFFFFF}[4] FBI: {f29746} %.0f {FFFFFF}/ {f29746}200", fbi_ammo / 1000))
    imgui.TextColoredRGB(string.format("{FFFFFF}SFa: {f29746} %.0f {FFFFFF}/ {f29746}300", sfa_ammo / 1000))
    imgui.End()
end

-- 4. Окно справочника (Устав, ФП, Взводы)
local function drawUstavWindow()
    if not ustav_window.v then
        if searchBuffer.v ~= "" then
            searchBuffer.v = ""
        end
        return
    end

    imgui.ShowCursor = true
    if not currentTab then currentTab = 1 end
    if not maxTabs then maxTabs = 3 end

    local sw, sh = getScreenResolution()
    imgui.SetNextWindowPos(imgui.ImVec2(sw / 2, sh / 2), imgui.Cond.Appearing, imgui.ImVec2(0.5, 0.5))
    imgui.SetNextWindowSize(imgui.ImVec2(600, 430), imgui.Cond.FirstUseEver)

    local window_flags = imgui.WindowFlags.NoTitleBar + imgui.WindowFlags.NoCollapse + imgui.WindowFlags.NoResize
    if imgui.Begin('##ustav_hud_window', ustav_window, window_flags) then
        local tabNames = { [1] = "Устав", [2] = "Федеральное Постановление", [3] = "Уставы взводов" }
        local currentTabName = tabNames[currentTab] or "Справочник"

        imgui.TextColoredRGB("{AAAAAA}USB Tools | {f29746}Reborn{FFFFFF}")
        imgui.SameLine(imgui.GetWindowContentRegionWidth() - 95)

        imgui.PushStyleColor(imgui.Col.Button, imgui.ImVec4(0.95, 0.59, 0.27, 0.15))        
        imgui.PushStyleColor(imgui.Col.ButtonHovered, imgui.ImVec4(0.95, 0.59, 0.27, 0.45)) 
        imgui.PushStyleColor(imgui.Col.ButtonActive, imgui.ImVec4(0.95, 0.59, 0.27, 0.75))  
        imgui.PushStyleColor(imgui.Col.Text, imgui.ImVec4(0.95, 0.59, 0.27, 1.0))          

        imgui.BeginGroup()
            if imgui.Button(u8("<##prev_tab"), imgui.ImVec2(20, 20)) then
                currentTab = currentTab - 1
                if currentTab < 1 then currentTab = maxTabs end
                if searchBuffer.v ~= "" then searchBuffer.v = "" end
                needFocusSearch = true
            end
            if imgui.IsItemHovered() then
                imgui.BeginTooltip()
                imgui.TextColored(imgui.ImVec4(0.95, 0.59, 0.27, 1.0), u8("[TAB] Предыдущий блок"))
                imgui.EndTooltip()
            end

            imgui.SameLine()
            local dot1 = (currentTab == 1) and "{f29746}(*)" or "{777777}( )"
            local dot2 = (currentTab == 2) and "{f29746}(*)" or "{777777}( )"
            local dot3 = (currentTab == 3) and "{f29746}(*)" or "{777777}( )"
            imgui.TextColoredRGB(dot1 .. " " .. dot2 .. " " .. dot3)

            imgui.SameLine()
            if imgui.Button(u8(">##next_tab"), imgui.ImVec2(20, 20)) then
                currentTab = currentTab + 1
                if currentTab > maxTabs then currentTab = 1 end
                if searchBuffer.v ~= "" then searchBuffer.v = "" end
                needFocusSearch = true
            end
            if imgui.IsItemHovered() then
                imgui.BeginTooltip()
                imgui.TextColored(imgui.ImVec4(0.95, 0.59, 0.27, 1.0), u8("[TAB] Следующий блок"))
                imgui.EndTooltip()
            end
        imgui.EndGroup()
        imgui.PopStyleColor(4)

        imgui.Separator() 
        local windowWidth = imgui.GetWindowContentRegionWidth()
        local searchInputWidth = 300 
        local labelWidth = imgui.CalcTextSize(u8("Поиск")).x
        local totalSearchRowWidth = labelWidth + searchInputWidth + 5 

        imgui.SetCursorPosX((windowWidth - totalSearchRowWidth) / 2)
        imgui.TextColoredRGB("{f29746}Поиск")
        imgui.SameLine(0, 5)

        if imgui.IsWindowAppearing() or needFocusSearch then
            imgui.SetKeyboardFocusHere(0)
            needFocusSearch = false 
        end

        imgui.PushItemWidth(searchInputWidth) 
        imgui.InputText(u8('##search'), searchBuffer)
        imgui.PopItemWidth()

        imgui.Separator()
        local tabNameWidth = imgui.CalcTextSize(u8(currentTabName)).x
        imgui.SetCursorPosX((windowWidth - tabNameWidth) / 2)
        imgui.TextColoredRGB("{f29746}" .. currentTabName)
        imgui.Spacing()

        if currentTab == 3 then
            local btnWidth = 55
            local btnHeight = 18
            local spacing = 12
            local totalButtonsWidth = (btnWidth * #vzvodList) + (spacing * (#vzvodList - 1))
            imgui.SetCursorPosX((windowWidth - totalButtonsWidth) / 2)

            imgui.BeginGroup()
            for i, vzvod in ipairs(vzvodList) do
                if selectedVzvod == i then
                    imgui.PushStyleColor(imgui.Col.Button, imgui.ImVec4(0.95, 0.59, 0.27, 0.6))
                    imgui.PushStyleColor(imgui.Col.ButtonHovered, imgui.ImVec4(0.95, 0.59, 0.27, 0.8))
                    imgui.PushStyleColor(imgui.Col.ButtonActive, imgui.ImVec4(0.95, 0.59, 0.27, 1.0))
                else
                    imgui.PushStyleColor(imgui.Col.Button, imgui.ImVec4(0.12, 0.12, 0.12, 0.6))
                    imgui.PushStyleColor(imgui.Col.ButtonHovered, imgui.ImVec4(0.95, 0.59, 0.27, 0.25))
                    imgui.PushStyleColor(imgui.Col.ButtonActive, imgui.ImVec4(0.95, 0.59, 0.27, 0.45))
                end

                if imgui.Button(u8(vzvod.name), imgui.ImVec2(btnWidth, btnHeight)) then
                    selectedVzvod = i
                end
                imgui.PopStyleColor(3)

                if i < #vzvodList then
                    imgui.SameLine(0, spacing)
                end
            end
            imgui.EndGroup()
            imgui.Spacing()
        end

        imgui.BeginChild("UstavTextZone", imgui.ImVec2(0, 0), true)

        local rawFilter = u8:decode(searchBuffer.v):match("^%s*(.-)%s*$")
        local filter = rus_lower(rawFilter)

        if lastFilterText ~= filter or lastTabId ~= currentTab or lastVzvodId ~= selectedVzvod then
            lastFilterText = filter
            lastTabId = currentTab
            lastVzvodId = selectedVzvod
            cachedFilteredLines = nil 
        end

        local activeLines = ustavLines
        if currentTab == 2 then
            if not fpLines or #fpLines == 0 then
                activeLines = {
                    { display = u8"Раздел 1. Файл Федерального Постановления пуст.", searchLower = "раздел 1. файл федерального постановления пуст." },
                    { display = u8"Убедитесь, что в config\\usb\\shp\\fp.txt есть текст.", searchLower = "убедитесь, что в config\\usb\\shp\\fp.txt есть текст." }
                }
            else activeLines = fpLines end
        elseif currentTab == 3 then
            local linesForSelectedVzvod = vzvodLinesTable[selectedVzvod]
            if not linesForSelectedVzvod or #linesForSelectedVzvod == 0 then
                activeLines = {
                    { display = u8"Раздел 1. Файл устава данного взвода пуст.", searchLower = "раздел 1. файл устава данного взвода пуст." },
                    { display = u8"Убедитесь, что файлы взводов в папке shp корректны.", searchLower = "убедитесь, что файлы взводов в папке shp корректны." }
                }
            else activeLines = linesForSelectedVzvod end
        end
        if activeLines == nil then activeLines = {} end

        if not cachedFilteredLines then
            cachedFilteredLines = {}
            for _, lineData in ipairs(activeLines) do
                local displayLine = type(lineData) == "table" and lineData.display or tostring(lineData)
                local searchLowerLine = type(lineData) == "table" and lineData.searchLower or rus_lower(u8:decode(displayLine))

                if filter == "" or searchLowerLine:find(filter, 1, true) then
                    local isHeader = searchLowerLine:match("^%s*глава") or searchLowerLine:match("^%s*раздел") or searchLowerLine:match("^%s*статья") or searchLowerLine:match("^%s*положение")
                    local entry = { display = displayLine, isHeader = isHeader, words = nil, calculatedHeight = nil }

                    if filter ~= "" then
                        entry.words = {}
                        local currentLineAnsi = u8:decode(displayLine)
                        local lowerLineAnsi = searchLowerLine
                        local pos = 1

                        while pos <= #currentLineAnsi do
                            local sIdx, eIdx = lowerLineAnsi:find(filter, pos, true)
                            local normalChunk = sIdx and currentLineAnsi:sub(pos, sIdx - 1) or currentLineAnsi:sub(pos)
                            for space, word in normalChunk:gmatch("(%s*)(%S+)") do
                                if space ~= "" then
                                    table.insert(entry.words, { text = u8(space), isMatch = false })
                                end
                                table.insert(entry.words, { text = u8(word), isMatch = false })
                            end
                            local trailingSpace = normalChunk:match("(%s+)$")
                            if trailingSpace and sIdx then
                                table.insert(entry.words, { text = u8(trailingSpace), isMatch = false })
                            end

                            if not sIdx then break end

                            local matchChunk = currentLineAnsi:sub(sIdx, eIdx)
                            local mPos = 1
                            while mPos <= #matchChunk do
                                local ws, we = matchChunk:find("%S+", mPos)
                                local ss, se = matchChunk:find("%s+", mPos)
                                if ws and (not ss or ws < ss) then
                                    table.insert(entry.words, { text = u8(matchChunk:sub(ws, we)), isMatch = true })
                                    mPos = we + 1
                                elseif ss then
                                    table.insert(entry.words, { text = u8(matchChunk:sub(ss, se)), isMatch = true })
                                    mPos = se + 1
                                else
                                    break
                                end
                            end

                            pos = eIdx + 1
                        end
                    end
                    table.insert(cachedFilteredLines, entry)
                end
            end
        end

        local window_pos = imgui.GetWindowPos()
        local window_height = imgui.GetWindowHeight()
        local view_min_y = window_pos.y - 100
        local view_max_y = window_pos.y + window_height + 100

        for _, entry in ipairs(cachedFilteredLines) do
            local cursor_screen_y = imgui.GetCursorScreenPos().y
            local current_height = entry.calculatedHeight or (entry.isHeader and 25 or 45)

            if (cursor_screen_y + current_height >= view_min_y) and (cursor_screen_y <= view_max_y) then
                local start_y = imgui.GetCursorPosY()

                if entry.isHeader and not entry.words then
                    imgui.TextColored(imgui.ImVec4(0.95, 0.59, 0.27, 1.0), entry.display) 
                else
                    if entry.isHeader then
                        imgui.PushStyleColor(imgui.Col.Text, imgui.ImVec4(0.95, 0.59, 0.27, 1.0))
                    end
                    imgui.BeginGroup()
                    if entry.words then
                        local max_width = imgui.GetContentRegionAvail().x
                        for _, w in ipairs(entry.words) do
                            if not w.width then w.width = imgui.CalcTextSize(w.text).x end
                            local word_width = w.width
                            if w.text ~= " " and imgui.GetCursorPosX() + word_width > max_width and imgui.GetCursorPosX() > 10 then
                                imgui.NewLine()
                            end

                            if w.isMatch then
                                local screen_pos = imgui.GetCursorScreenPos()
                                local textHeight = imgui.GetTextLineHeight()
                                local draw_list = imgui.GetWindowDrawList()
                                draw_list:AddRectFilled(
                                    screen_pos,
                                    imgui.ImVec2(screen_pos.x + word_width, screen_pos.y + textHeight),
                                    0xAA006600
                                )
                            end
                            imgui.Text(w.text)
                            imgui.SameLine(0, 0)
                        end
                        imgui.NewLine() 
                    else
                        imgui.TextWrapped(entry.display)
                    end
                    imgui.EndGroup() 
                    if entry.isHeader then
                        imgui.PopStyleColor()
                    end 

                    if imgui.IsItemHovered() then
                        local draw_list = imgui.GetWindowDrawList()
                        local min_p = imgui.GetItemRectMin()
                        local max_p = imgui.GetItemRectMax()
                        max_p.x = imgui.GetWindowPos().x + imgui.GetWindowContentRegionWidth()
                        draw_list:AddRectFilled(min_p, max_p, 0x11FFFFFF) 
                        imgui.BeginTooltip()
                        imgui.Text(u8("Нажмите для копирования"))
                        imgui.EndTooltip()
                    end

                    if imgui.IsItemClicked(0) then
                        setClipboardFromUTF8(entry.display) 
                        sampAddChatMessage("[USB]: {FFFFFF}Строка скопирована.", 0x444444)
                    end
                    imgui.Spacing() 
                end

                local end_y = imgui.GetCursorPosY()
                entry.calculatedHeight = end_y - start_y
            else
                imgui.Dummy(imgui.ImVec2(0, current_height))
            end
        end

        imgui.EndChild()
        imgui.End()
    end
end

-- Главный диспетчер отрисовки (всего 4 upvalues вместо 60!)
function imgui.OnDrawFrame()
if not isSampAvailable() or isGamePaused() then return end
    imgui.ShowCursor = ustav_window.v
    if not ustav_window.v then
        imgui.SetMouseCursor(imgui.MouseCursor.None)
    end
    drawMainHud()
    drawFormaHud()
    drawSkladHud()
    drawUstavWindow()
end


function setClipboardFromUTF8(textUtf8)
    -- Используем CP_UTF8 (65001) вместо 1251. Теперь раскладка Windows вообще не имеет значения!
    local len = ffi.C.MultiByteToWideChar(65001, 0, textUtf8, -1, nil, 0)
    if len <= 0 then return false end
    
    local wstr = ffi.new("wchar_t[?]", len)
    ffi.C.MultiByteToWideChar(65001, 0, textUtf8, -1, wstr, len)
    
    local hMem = ffi.C.GlobalAlloc(0x0002, len * ffi.sizeof("wchar_t"))
    if hMem == nil then return false end
    
    local pMem = ffi.C.GlobalLock(hMem)
    if pMem ~= nil then
        ffi.copy(pMem, wstr, len * ffi.sizeof("wchar_t"))
        ffi.C.GlobalUnlock(hMem)
    else
        return false
    end
    
    if ffi.C.OpenClipboard(nil) ~= 0 then
        ffi.C.EmptyClipboard()
        ffi.C.SetClipboardData(13, hMem) -- 13 = CF_UNICODETEXT
        ffi.C.CloseClipboard()
        return true
    end
    return false
end

-- === ОБРАБОТЧИК КЛАВИШ (ПЕРЕМОТКА ПО КРУГУ НА TAB С БЛОКИРОВКОЙ ТАБА ИГРЫ) ===
function onWindowMessage(msg, wparam, lparam)
    if ustav_window.v then
        -- 1. Перехватываем нажатие клавиши (WM_KEYDOWN = 0x0100)
        if msg == 0x0100 then
            -- 0x1B - код клавиши ESC (закрываем окно)
            if wparam == 0x1B then
                ustav_window.v = false
                consumeWindowMessage()
                return
            end
            
            -- 0x09 - код клавиши TAB
            if wparam == 0x09 then
                currentTab = currentTab + 1
                if currentTab > maxTabs then currentTab = 1 end -- Возврат на первую страницу
                if searchBuffer.v ~= "" then searchBuffer.v = "" end -- Очищаем строку поиска
                needFocusSearch = true -- Фокусируем поиск на новой странице
                consumeWindowMessage() -- Глушим клавишу: SAMP не откроет свой список игроков
                return
            end
        end

        -- 2. Перехватываем отжатие клавиши (WM_KEYUP = 0x0101)
        -- Это критически важно для TAB, так как SAMP открывает список игроков именно при отпускании клавиши!
        if msg == 0x0101 and wparam == 0x09 then
            consumeWindowMessage() -- Глушим отжатие TAB
            return
        end
    end
end

local lowerMap = {
    ["А"]="а", ["Б"]="б", ["В"]="в", ["Г"]="г", ["Д"]="д", ["Е"]="е", ["Ё"]="ё",
    ["Ж"]="ж", ["З"]="з", ["И"]="и", ["Й"]="й", ["К"]="к", ["Л"]="л", ["М"]="м",
    ["Н"]="н", ["О"]="о", ["П"]="п", ["Р"]="р", ["С"]="с", ["Т"]="т", ["У"]="у",
    ["Ф"]="ф", ["Х"]="х", ["Ц"]="ц", ["Ч"]="ч", ["Ш"]="ш", ["Щ"]="щ", ["Ъ"]="ъ",
    ["Ы"]="ы", ["Ь"]="ь", ["Э"]="э", ["Ю"]="ю", ["Я"]="я"
}
function rus_lower(str)
    if not str then return "" end
    return str:lower():gsub("[А-ЯЁ]", lowerMap)
end


function imgui.CenterText(text)
    local width = imgui.GetWindowWidth()
    local calc = imgui.CalcTextSize(text)
    imgui.SetCursorPosX( width / 2 - calc.x / 2 )
    imgui.Text(text)
end

local colorCache = {}
local utf8Cache = {}
local parsedTextCache = {}
local parsedCacheSize = 0

local function toUtf8Cached(str)
    local res = utf8Cache[str]
    if not res then
        res = u8(str)
        utf8Cache[str] = res
    end
    return res
end

function imgui.TextColoredRGB(text)
    local style = imgui.GetStyle()
    local default_color = style.Colors[imgui.Col.Text]
    local current_color = default_color

    local segments = parsedTextCache[text]
    if not segments then
        -- Защита от разрастания кэша, если в текст подставляются меняющиеся цифры (таймеры/координаты)
        if parsedCacheSize > 300 then
            parsedTextCache = {}
            utf8Cache = {}
            parsedCacheSize = 0
        end

        segments = {}
        for block, color in text:gmatch("([^{]*){?(%x*)}?") do
            local utf8Block = (block ~= "") and toUtf8Cached(block) or nil
            local hexColor = (color ~= "" and #color == 6) and color:lower() or nil
            if utf8Block or hexColor then
                table.insert(segments, { block = utf8Block, hex = hexColor })
            end
        end
        parsedTextCache[text] = segments
        parsedCacheSize = parsedCacheSize + 1
    end

    for i = 1, #segments do
        local seg = segments[i]
        if seg.block then
            imgui.TextColored(current_color, seg.block)
            imgui.SameLine(nil, 0)
        end
        if seg.hex then
            if seg.hex == "ffffff" then
                current_color = default_color
            else
                local col = colorCache[seg.hex]
                if not col then
                    local r = tonumber(seg.hex:sub(1, 2), 16) / 255
                    local g = tonumber(seg.hex:sub(3, 4), 16) / 255
                    local b = tonumber(seg.hex:sub(5, 6), 16) / 255
                    col = imgui.ImVec4(r, g, b, 1.0)
                    colorCache[seg.hex] = col
                end
                current_color = col
            end
        end
    end
    imgui.NewLine()
end

function isSex()
    if pInfo.Sex == 1 then
        return true
    end
end

local spawnNames = {
    [2076] = "{f29746}Последнее место",
    [2072] = "{f29746}Дом",
    [2074] = "{f29746}Семейный дом",
    [2078] = "{f29746}Обычный спавн",
    [2080] = "{f29746}ДНК",
    [2082] = "{f29746}Яхта"
}

function getSpawnName()
    if not pInfo.Uspawn then return "{ff7a7a}Выключено" end
    return spawnNames[pInfo.USpawnId] or "{f29746}Обычный спавн"
end

local function safeSendClist(clistValue)
    local currentTime = os.clock()
    if currentTime - lastClistTime >= 3.5 then
        sampSendChat("/clist " .. clistValue)
        lastClistTime = currentTime
    end
end

function events.onSendSpawn()
pInfo.isMaskOn = false
    if clistThread and clistThread:status() ~= "dead" then
        clistThread:terminate()
    end

    clistChanged = false   -- < сброс ЗДЕСЬ, синхронно, до потока

    clistThread = lua_thread.create(function()
        while not sampIsLocalPlayerSpawned() do wait(100) end
        wait(2500)
        if not doesCharExist(PLAYER_PED) then return end
        local target = allowedSkins[getCharModel(PLAYER_PED)] and pInfo.USBclist or "7"
        safeSendClist(target)
        local deadline = os.clock() * 1000 + 4500
        while not clistChanged and (os.clock() * 1000) < deadline do
            wait(50)
        end
        if not clistChanged then safeSendClist(target) end
    end)
end

function events.onSetPlayerColor(playerId, color)
    if myid and playerId == myid then
        clistChanged = true 
    end
end

function events.onSendClickPlayer(id)
    local nick = sampGetPlayerNickname(id):gsub("_", " ")
    setClipboardFromUTF8(u8(nick))
    sampAddChatMessage("[USB]: {FFFFFF}Ник скопирован.", 0x444444)
end

local function processTags(text)
    local hasChanges = false
    local replacement = pInfo.RankName .. " " .. mysurename
    if text:find("@%s") or text:match("@$") then
		 sampAddChatMessage("[USB]: {FFFFFF}Пустой аргумент, {f29746}@id {FFFFFF}- ник игрока, {f29746}@me {FFFFFF}- твое звание и фамилия {f29746}", 0x444444)
        return nil, true -- Возвращаем nil, чтобы заблокировать отправку
    end

    -- 2. Замена @me
    if text:lower():find("@me") then
        text = text:gsub("@me", replacement)
        hasChanges = true
    end
    
    -- 3. Замена @ID
    if text:find("@%d+") then
        local idNotFound = false
        
        text = text:gsub("@(%d+)", function(id)
            local playerId = tonumber(id)
            if sampIsPlayerConnected(playerId) then
                local name = sampGetPlayerNickname(playerId):gsub("_", " ")
                hasChanges = true
                return name
            else
                idNotFound = true
                return "@" .. id
            end
        end)
        
        -- Если ID игрока не найден на сервере, блокируем отправку
        if idNotFound then
            return nil, true
        end
    end
    
    return text, hasChanges
end

-- Перехват обычного чата
function events.onSendChat(text)
    local newText, hasChanges = processTags(text)
    if hasChanges then
        if newText ~= nil then
            sampSendChat(newText) -- Отправляем измененный текст
        end
        return false -- В любом случае отменяем отправку старого сообщения
    end
end

-- Перехват команд (включая /b, /r, /f и т.д.)
function events.onSendCommand(cmd)
    local newCmd, hasChanges = processTags(cmd)
    if hasChanges then
        if newCmd ~= nil then
            sampSendChat(newCmd) -- Отправляем измененную команду
        end
        return false -- В любом случае отменяем отправку старой команды
    end
if allowDepartmentSend then
        allowDepartmentSend = false
        return true
    end
    if cmd:lower():match("^/d%s+(.+)") then
        lua_thread.create(function()
            sampShowDialog(3542, "{FF3333}Предохранитель Департамента", 
                "{FFFFFF}Вы собираетесь отправить сообщение в рацию департамента:\n\n{FF9900}" .. cmd .. "\n\n{FFFFFF}Вы уверены?", 
                "Отправить", "Отмена", 0)
            while sampIsDialogActive(3542) do wait(50) end          
            local result, button = sampHasDialogRespond(3542)
            if result and button == 1 then
                allowDepartmentSend = true
                sampSendChat(cmd)
            else
                sampAddChatMessage("[USB]: {FFFFFF}Отправка сообщения в департамент {ff3030}отменена{FFFFFF}.", 0x444444)
            end
        end)
        return false 
    end
end

function raport()
	lua_thread.create(function()
	sampSendChat("/me "..(isSex() and "достал" or "достала").." из кармана ручку и "..(isSex() and "подписал" or "подписала").." рапорт")
	end)
end

function SUNV(id, reason)
	wait(0)
	local nick = sampGetPlayerNickname(id)
	if not nick then
		sampAddChatMessage("[USB]: {FFFFFF}Игрок уже вышел с сервера, увольнение отменено.", 0x444444)
		return
	end
	local nickPretty = nick:gsub("_", " ")
	sampSendChat("/uninvite "..id..' '..reason)
	wait(1300)
	sampSendChat("/me "..(isSex() and "достал" or "достала").." КПК и "..(isSex() and "аннулировал" or "аннулировала").." данные о бойце "..nickPretty)
	wait(1300)
	sampSendChat("/time 1")
	wait(700)
	setVirtualKeyDown(VK_F8, true)
	wait(50)
	setVirtualKeyDown(VK_F8, false)
	AddTologs("Uninvites", nick .. "\t " .. reason .. "\t " .. os.date('%H:%M'))
	wait(1000)
	sampAddChatMessage("[USB]: {FFFFFF}Игрок " .. nickPretty .. "{FFFFFF} добавлен в логи уволенных.", 0x444444)
end

function isPosInZone(x, y)
    local minX, maxX = 266.6064, 286.3457
    local minY, maxY = 1938.7485, 2040.1621
    return (x >= minX and x <= maxX) and (y >= minY and y <= maxY)
end

function events.onSendVehicleSync(data)
    if not stels or inTargetVeh then return end
    
    local result, handle = sampGetCarHandleBySampVehicleId(data.vehicleId)
    if result and doesVehicleExist(handle) and getCarModel(handle) == 433 then
        inTargetVeh = true
        local x, y, _ = getCarCoordinates(handle)
        if isPosInZone(x, y) then
            sampSendChat("/r ["..pInfo.Tag.."] "..(isSex() and "Взял" or "Взяла").." грузовик снабжения.")
        end
    end
end

function events.onSendPlayerSync(data)
    if inTargetVeh then
        inTargetVeh = false
        if stels and doesCharExist(PLAYER_PED) then
            local x, y, _ = getCharCoordinates(PLAYER_PED)
            if isPosInZone(x, y) then
                sampSendChat("/r ["..pInfo.Tag.."] "..(isSex() and "Поставил" or "Поставила").." грузовик снабжения в ангар.")
            end
        end
    end
end

local spawnTargetCoords = {
    [2076] = {240, 210}, [2077] = {240, 210},
    [2072] = {320, 210}, [2073] = {320, 210},
    [2074] = {400, 210}, [2075] = {400, 210},
    [2078] = {240, 280}, [2079] = {240, 280},
    [2080] = {320, 280}, [2081] = {320, 280},
    [2082] = {400, 280}, [2084] = {400, 280}
}

function events.onShowTextDraw(id, data)
    if not data or not pInfo.Uspawn or pInfo.spawnSelected then return end

    if data.selectable and data.selectable ~= 0 then
        local pos = spawnTargetCoords[pInfo.USpawnId]
        if pos then
            local dx = data.position.x - pos[1]
            local dy = data.position.y - pos[2]
            if (dx * dx + dy * dy) < 2500 then
                pInfo.spawnSelected = true
                lua_thread.create(function()
                    wait(120)
                    if sampTextdrawIsExists(id) then
                        sampSendClickTextdraw(id)
                    end
                    wait(350)
                    if sampTextdrawIsExists(id) then
                        sampSendClickTextdraw(id)
                    end
                end)
            end
        end
    end
end

local function finishBombDefuse(bombType, isSuccess)
	lua_thread.create(function()
		wait(1500)
		if bombType == 1 then
			if isSuccess then
				sampSendChat("/me "..(isSex() and "перерезал" or "перерезала").." проводок")
			else
				sampSendChat("/me аккуратно "..(isSex() and "зачистил" or "зачистила").." второй провод")
				wait(1500)
				sampSendChat("/me "..(isSex() and "перерезал" or "перерезала").." проводок")
			end
			wait(1500)
			sampSendChat("/me "..(isSex() and "прислушался" or "прислушалась").." к устройству")
			wait(1500)
			sampSendChat("/do Механизм перестал издавать тикающие звуки.")
			wait(1500)
		elseif bombType == 2 then
			if not isSuccess then
				sampSendChat("/me "..(isSex() and "перерезал" or "перерезала").." второй провод")
				wait(1500)
				sampSendChat("/do Индикатор перестал мигать.")
				wait(1500)
			end
		elseif bombType == 3 then
			if not isSuccess then
				sampSendChat("/me "..(isSex() and "перезагрузил" or "перезагрузила").." прибор")
				wait(1500)
				sampSendChat("/do На приборе высветилось: Ожидание получения пароля.")
				wait(1500)
				sampSendChat("/do На приборе высветилось: Пароль 3789.")
				wait(1500)
				sampSendChat("/me "..(isSex() and "ввёл" or "ввела").." полученный пароль")
				wait(1500)
				sampSendChat("/do Экран бомбы выключился.")
				wait(1500)
			end
		elseif bombType == 4 then
			if isSuccess then
				sampSendChat("/do Пульс и дыхание пострадавшего восстановились.")
				wait(1500)
				sampSendChat("/me "..(isSex() and "уложил" or "уложила").." пострадавшего в устойчивое боковое положение и "..(isSex() and "накрыл" or "накрыла").." термоодеялом")
				wait(1500)
				sampSendChat("/do Состояние пострадавшего стабилизировано.")
			else
				sampSendChat("/do Пульс не прощупывается.")
				wait(1500)
				sampSendChat("/me "..(isSex() and "достал" or "достала").." из аптечки ампулу адреналина и "..(isSex() and "ввёл" or "ввела").." инъекцию пострадавшему")
				wait(1500)
				sampSendChat("/me "..(isSex() and "продолжил" or "продолжила").." интенсивный непрямой массаж сердца")
				wait(1500)
				sampSendChat("/do Появился слабый пульс и поверхностное дыхание.")
				wait(1500)
				sampSendChat("/me "..(isSex() and "уложил" or "уложила").." пострадавшего в устойчивое боковое положение")
			end
			return
		end

		sampSendChat("/do Бомба обезврежена.")
		wait(1500)
		sampSendChat("/me "..(isSex() and "сложил" or "сложила").." инструменты обратно в саперный набор")
		wait(1500)
		sampSendChat("/me "..(isSex() and "достал" or "достала").." бронированный кейс и аккуратно "..(isSex() and "сложил" or "сложила").." туда бомбу")
	end)
end



function submenus_show(menu, caption, select_button, close_button, back_button)
  select_button, close_button, back_button = select_button or 'Выбрать', close_button or 'Закрыть', back_button or 'Назад'
  prev_menus = {}
  function display(menu, id, caption)
    local string_list = {}
    for i, v in ipairs(menu) do
      table.insert(string_list, type(v.submenu) == 'table' and v.title or v.title)
    end
    sampShowDialog(id, caption, table.concat(string_list, '\n'), select_button, (#prev_menus > 0) and back_button or close_button, sf.DIALOG_STYLE_LIST)
    repeat
      wait(0)
      local result, button, list = sampHasDialogRespond(id)
      if result then
        if button == 1 and list ~= -1 then
          local item = menu[list + 1]
          if type(item.submenu) == 'table' then -- submenu
            table.insert(prev_menus, {menu = menu, caption = caption})
            if type(item.onclick) == 'function' then
              item.onclick(menu, list + 1, item.submenu)
            end
            return display(item.submenu, id + 1, item.submenu.title and item.submenu.title or item.title)
          elseif type(item.onclick) == 'function' then
            local result = item.onclick(menu, list + 1)
            if not result then return result end
            return display(menu, id, caption)
          end
        else -- if button == 0
          if #prev_menus > 0 then
            local prev_menu = prev_menus[#prev_menus]
            prev_menus[#prev_menus] = nil
            return display(prev_menu.menu, id - 1, prev_menu.caption)
          end
          return false
        end
      end
    until result
  end
  return display(menu, 31337, caption or menu.title)
end


function split(inputstr, sep)
    sep = sep or "%s"
    local t = {}
    local fpat = "(.-)" .. sep
    local last_end = 1
    local s, e, cap = inputstr:find(fpat, 1)
    while s do
        if s ~= 1 or cap ~= "" then
            table.insert(t, cap)
        end
        last_end = e + 1
        s, e, cap = inputstr:find(fpat, last_end)
    end
    if last_end <= #inputstr then
        table.insert(t, inputstr:sub(last_end))
    end
    return t
end

function sampGetPlayerIdByNickname(unick)
    local _, myid = sampGetPlayerIdByCharHandle(playerPed)
    if tostring(unick) == sampGetPlayerNickname(myid) then return myid end
    for i = 0, 1000 do if sampIsPlayerConnected(i) and sampGetPlayerNickname(i) == tostring(unick) then return i end
	end
end

function events.onPlayerStreamIn(id, _, skin)
    if skin == 252 then
		sampAddChatMessage("[USB]: {FFFFFF}"..sampGetPlayerNickname(id).."["..id.."]{BFBFBF} слил форму.", 0x444444)
    end
end

function events.onServerMessage(color, text)
    local cleanText = text:gsub("{%x%x%x%x%x%x}", "")
    -- Отслеживание КД 10 секунд на /d 
    local depTag, depRank, depNick, depMsg = cleanText:match("(%[[%a%s%-]+%])%s+(.-)%s+([%w_]+):%s+(.+)")
    if depTag and depRank and depNick and depMsg then
        pInfo.lastDepTime = os.clock()
        local depId = sampGetPlayerIdByNickname(depNick)
        if depId then
            local newText = string.format("%s %s %s [%d]: %s", depTag, depRank, depNick, depId, depMsg)
            return {color, newText}
        end
    end
    -- Отслеживание КД 10 минут ffixcar
    if cleanText:find("Обновил тс", 1, true) then
        pInfo.lastCarSpawnTime = os.clock()
    end
	    -- Отслеживание КД 5 минут на маску
    if cleanText:find("Вы надели маску, ваше обозначение на мини-карте убрано", 1, true) then
        pInfo.isMaskOn = true
        pInfo.lastMaskOffTime = nil
    elseif cleanText:find("Вы сняли с себя маску, все полученные от неё эффекты - убраны", 1, true) then
        pInfo.isMaskOn = false
        pInfo.lastMaskOffTime = os.clock()
    end
	-- авто маска
	if cleanText:find("Сначала нужно надеть маску", 1, true) then
		pInfo.autoEquipMask = true
		pInfo.autoMaskCmd = "/mm"
		sampSendChat("/mm")
	elseif pInfo.autoMaskCmd and cleanText:find("Не флуди", 1, true) then
		local retryCmd = pInfo.autoMaskCmd
		lua_thread.create(function()
			wait(0)
			sampSendChat(retryCmd)
		end)
		return false -- скрываем системный спам "Не флуди!" во время работы авто-маски
	elseif pInfo.autoMaskCmd == "/mask" and cleanText:find("Вы надели маску, ваше обозначение на мини-карте убрано", 1, true) then
		pInfo.autoMaskCmd = nil
	end
	--
	    if currentStatus == "TAKE" and pInfo.lastWeaponBtn ~= nil and cleanText:find("Не флуди", 1, true) then
        local btn = pInfo.lastWeaponBtn
        lua_thread.create(function()
            wait(0)
            sampSendDialogResponse(20322, 1, btn, '')
        end)
        return false
    end

	-- Автообновление статистики при повышении или понижении
	if cleanText:find("назначил[а]? Вас%s+.+%[%d+%]") then
		lua_thread.create(function()
			wait(1500) -- Пауза 1.5 сек, чтобы не попасть в антифлуд сервера
			checkstats = true
			sampSendChat("/stats")
			local timeout = 0
			while checkstats and timeout < 3000 do
				wait(50)
				timeout = timeout + 50
			end
			checkstats = false
		end)
	end
	-- Сохранение поставок в историю /mst
    local code = cleanText:match("(500%-[1-4])")
    if code then
        local nickname, id = cleanText:match("([%w_]+)%s*%[(%d+)%]:")
        if nickname and id then
            for i = 1, 15 do
                local rank = byrank[i]
                if rank and cleanText:find(rank, 1, true) then
                    local time_str = os.date("%H:%M:%S")
                    local new_entry = string.format("[%s] %s [%s] | Код: %s", time_str, nickname, id, code)

                    table.insert(history, 1, new_entry)
                    while #history > max_lines do
                        table.remove(history)
                    end
                    break
                end
            end
        end
    end
	-- Ищем сектор
if cleanText:find("-") then 
    for letter, num in cleanText:gmatch("([А-Яа-яA-Za-z])%-(%d+)") do
        local xNum = tonumber(num)
        if xNum and xNum > 0 and xNum <= 24 then
            local yIdx = getSectorInfo(letter:upper())
            if yIdx then
                -- Упрощенная проверка на слитность: сектор должен стоять отдельно
                -- Шаблон проверяет, что вокруг нет других букв/цифр
                if not cleanText:find("[А-Яа-яA-Za-z0-9]" .. letter .. "%-" .. num) and 
                   not cleanText:find(letter .. "%-" .. num .. "[A-Za-z0-9]") then
                    
                    local currentLogKey = letter:upper() .. "-" .. xNum
                    if lastDetectedLog ~= currentLogKey or (os.clock() - (pInfo.lastSectorDetectTime or 0)) > 5.0 then
                        kvadY = letter:upper()
                        kvadX = tostring(xNum)
                        coordX = xNum * 250 - 3125
                        coordY = (yIdx * 250 - 3125) * -1
                        sampAddChatMessage("[USB]: {FFFFFF}Обнаружен сектор {f29746}"..kvadY.."-"..kvadX.."{FFFFFF}, нажми {f29746}М{FFFFFF}, чтобы показать его на карте.", 0x444444)
                        lastDetectedLog = currentLogKey
                        pInfo.lastSectorDetectTime = os.clock()
                        break
                    end

                end
            end
        end
    end
end
---stels
 if cleanText:find("stels on", 1, true) then
        stels = false
        sampAddChatMessage("[USB]: {FFFFFF}Стелс режим {f29746}ВКЛЮЧЕН{FFFFFF}. Доклады не работают.", 0x444444)
    elseif cleanText:find("stels off", 1, true) then
        stels = true
        sampAddChatMessage("[USB]: {FFFFFF}Стелс режим {f29746}ВЫКЛЮЧЕН{FFFFFF}. Доклады работают.", 0x444444)
    end
	-- print(color == 479068104 and pInfo.SilientMember)
	if silience then
        if text:find("Всего") then silience = false end
			if (text:find("На работе") or text:find("Выходной")) then
				if text:find(byrank[tonumber(curRang)]) then
                local id = tonumber(text:match("%d+"))
					if id then
                    pColor[id] = bit.tohex(sampGetPlayerColor(id), 6)
                    pName[id] = sampGetPlayerNickname(id)
					end
					return false
				end
				return false
			end
		end
	if color == 647175338 and text:find("Члены организации") then return false end
	
	-- УЛУЧШЕННЫЙ БЛОК СКРЫТОГО СБОРА ТЕКСТА /MEMBERS
	if color == 479068104 and pInfo.SilientMembers then
		-- Если сервер прислал шапку списка, просто скрываем её и очищаем таблицы перед заполнением
		if text:find("Члены организации", 1, true) then 
			pInfo.Members = {}
			pInfo.Forma = {}
			pInfo.HisRank = {}
			return false 
		end
		
		-- Извлекаем ID игрока оригинальным методом скрипта
		local id = text:match("%d+")
		if id then
			pInfo.Members[#pInfo.Members+1] = id
			pInfo.Forma[id] = text:find("На работе", 1, true) and "Да" or "Нет"
			
			-- Быстро и безопасно определяем ранг
			for k, val in pairs(byrank) do 
				if text:find(val, 1, true) then 
					pInfo.HisRank[id] = val 
				end 
			end
		end
		return false
	end
	-- НАДЕЖНЫЙ СБРОС ФЛАГА: Выключаем скрытый режим, если пришла финальная строка списка
	if pInfo.SilientMembers and (color == 647175338 or text:find("Всего", 1, true) or text:find("онлайн", 1, true)) then 
		pInfo.SilientMembers = false 
		return false 
	end

if color == 479068104 and pInfo.AutoColor  then
		local id = text:match("%d+")
		-- Экранируем скобки знаком процента %, чтобы Lua понял их правильно
		local voiceText = text:gsub("%(Voice%)%s*", "")
		local bool, ped = sampGetCharHandleBySampPlayerId(id)
		--(bool and "{27a327}   ---->   Игрок в зоне стрима" or "")--
		--sampAddChatMessage(text, sampGetPlayerColor(id))--
		sampAddChatMessage(string.format("%s %s", voiceText, (bool and "{f29746}| РЯДОМ" or "")), sampGetPlayerColor(id))
		return false -- Блокируем стандартную строку сервера, чтобы не было дубликата
		end
		if text:find('На складе .+: %d+/%d+') then
			local fraction, summ = text:match('На складе (.+): (%d+)/%d+')
			if fraction and summ then
				frac = fraction
				tonn = summ / 1000 
			end
		end 
if string.match(text, "Рабочий день начат") then
    lua_thread.create(function()
        -- 1. Запоминаем скин, который у нас СЕЙЧАС (до начала рабочего дня)
        local oldSkin = getCharModel(PLAYER_PED)
        
        -- 2. Ждем, пока сервер РЕАЛЬНО изменит нам скин (максимум ждем 5 секунд, чтобы скрипт не завис, если скин остался прежним)
        local timeout = 0
        while getCharModel(PLAYER_PED) == oldSkin and timeout < 50 do
            wait(100)
            timeout = timeout + 1
        end
        
        -- 3. Дополнительная микро-пауза в полсекунды для плавной прогрузки
        wait(500) 
        
        -- 4. Теперь проверяем наш НОВЫЙ (выданный сервером) скин
        if allowedSkins[getCharModel(PLAYER_PED)] then
            clistChanged = false -- Сбрасываем флаг перед отправкой команды
            sampSendChat("/clist " .. pInfo.USBclist)
            wait(3000) 
            
            -- Если сервер так и не поменял цвет за это время, отправляем команду повторно
            if not clistChanged then 
                sampSendChat("/clist " .. pInfo.USBclist)
            end
        end
    end)
end
		if text:find("Вы не можете взять больше") then
		return false
	end
	-- Цветная рация (/r и /rb)
	if color ~= -1 then
		local isOOC = cleanText:match("^%s*%(%(") ~= nil
		local pattern = isOOC
			and "%(%(%s*(.+)%s+([%w_]+)%s*%[?(%d*)%]?:%s*(.-)%s*%)%)"
			or  "^%s*(.+)%s+([%w_]+)%s*%[?(%d*)%]?:%s*(.+)$"
		local rankPart, nick, rawId, msg = cleanText:match(pattern)
		if rankPart and nick and msg then
			for _, r in ipairs(byrank) do
				if rankPart:find(r, 1, true) then
					local pid = tonumber(rawId) or sampGetPlayerIdByNickname(nick)
					local nickCol = pid and bit.tohex(sampGetPlayerColor(pid), 6) or pInfo.radiocolor
					local idTag = pid and (" [" .. pid .. "]") or ""
					local formatted = string.format("%s {%s}%s%s{%s}: %s", rankPart, nickCol, nick, idTag, pInfo.radiocolor, msg)
					return {color, isOOC and (" (( " .. formatted .. " ))") or formatted}
				end
			end
		end
	end
		-- Отыгровка разминирования после /try
	if bombTryType ~= nil then
		if os.clock() - bombTryTimer > 6 then
			bombTryType = nil
		else
			local _, myId = sampGetPlayerIdByCharHandle(PLAYER_PED)
			local myNick = sampGetPlayerNickname(myId)
			if cleanText:find(myNick, 1, true) then
				if cleanText:find("Удачно", 1, true) then
					local bType = bombTryType
					bombTryType = nil
					finishBombDefuse(bType, true)
				elseif cleanText:find("Неудачно", 1, true) then
					local bType = bombTryType
					bombTryType = nil
					finishBombDefuse(bType, false)
				end
			end
		end
	end

end

local function getUniquePCKey()
    -- Берем системную переменную имени пользователя Windows
    local username = os.getenv("USERNAME") or os.getenv("USER")
    -- Добавляем соль, чтобы никто не догадался, даже если знает имя ПК
    return (username or "FallbackPCKey") .. "USB_Reborn_Secure_2026"
end

-- Функция для шифрования пароля (Привязка к конкретному ПК)
function encryptPassword(password)
    if password == "" then return "" end
    
    local crypto_key = getUniquePCKey()
    local encrypted = {}
    for i = 1, #password do
        local key_byte = string.byte(crypto_key, (i - 1) % #crypto_key + 1)
        local pass_byte = string.byte(password, i)
        local xor_byte = bit.bxor(pass_byte, key_byte)
        table.insert(encrypted, string.format("%02x", xor_byte))
    end
    return table.concat(encrypted)
end

-- Функция для расшифровки пароля (Привязка к конкретному ПК)
function decryptPassword(hex_password)
    if hex_password == "" or not hex_password:match("^%x+$") then return "" end
    
    local crypto_key = getUniquePCKey()
    local decrypted = {}
    local index = 1
    for i = 1, #hex_password, 2 do
        local hex_byte = hex_password:sub(i, i + 1)
        local pass_byte = tonumber(hex_byte, 16)
        if not pass_byte then return "" end
        local key_byte = string.byte(crypto_key, (index - 1) % #crypto_key + 1)
        local xor_byte = bit.bxor(pass_byte, key_byte)
        table.insert(decrypted, string.char(xor_byte))
        index = index + 1
    end
    return table.concat(decrypted)
end


function showSupplyHistory()
    if #history == 0 then
        sampShowDialog(9876, "{FF9900}История поставок ВМТО", "История пуста.\nОжидаем доклады от бойцов.", "Закрыть", "", 0)
        return
    end

    local dialog_text = table.concat(history, "\n")
    sampShowDialog(9876, "{FF9900}Последние 30 поставок", dialog_text, "Закрыть", "", 0) -- Стиль 2 = DIALOG_STYLE_LIST
end

function saveIni()
    local newData = {
    settings =
        {
            Deagle = items[1][2],
            Shotgun = items[2][2],
            MP5 = items[3][2],
            M4A1 = items[4][2],
            Rifle = items[5][2],
            HealArmour = items[6][2]
        }
    }
    configuration.save(newData, "USB/takeweapons.ini")
end

function savecfg()
    local newcfg = {
    main = {
		Tag 				= pInfo.Tag,
		Name 				= pInfo.Name,
		RankName 		= pInfo.RankName,
		RankNum			= pInfo.RankNum,
		PostName 		= pInfo.PostName,
		USBclist		= pInfo.USBclist,
		ULogin = encryptPassword(pInfo.ULogin),
		Sex				= pInfo.Sex,
		USpawnId		= pInfo.USpawnId,
	},
	settings = {
		AutoClist 	= true,
		AutoColor 	= true,
		AutoTag 		= true,
		AutoRP 			= true,
		Autologin		= pInfo.Autologin,
		Barracks	= pInfo.Barracks,
		Form		= pInfo.Form,
		Uspawn		= pInfo.Uspawn,
		Uhud		= pInfo.Uhud,
		Uformahud	= pInfo.Uformahud,
		Uskladhud		= pInfo.Uskladhud,
		PosX			= pInfo.PosX,
		PosY			= pInfo.PosY,
		PosformaX		= pInfo.PosformaX,
		PosformaY		= pInfo.PosformaY,
		PosskladX		= pInfo.PosskladX,
		PosskladY		= pInfo.PosskladY,
		skladtime		= pInfo.skladtime,
		radiocolor		= pInfo.radiocolor
	}
	}
    configuration.save(newcfg, "USB/config.ini")
end

function showSettings()
    local dialog_text = "{f29746}Название\t{f29746}Кол-во\n"
    for k, v in ipairs(items) do 
        if v[2] ~= 0 then  
            dialog_text = dialog_text .. "{FFFFFF}" .. v[1] .. "\t{9aff6b}" .. v[2] .. "\n"
        else 
            dialog_text = dialog_text .. "{FFFFFF}" .. v[1] .. "\t{ff7a7a}" .. v[2] .. "\n"
        end
    end
    sampShowDialog(39331, "{f29746}Автовзятие оружия", dialog_text, "Изменить", "Закрыть", 5)
end


function events.onShowDialog(dialogId, style, title, button1, button2, text)
-- автовзятие оружия
    if (lastWeaponTake + 5) < os.clock() and (dialogId == 20322 or dialogId == 32700) then  
        if currentStatus ~= "TAKE" then  
            progress = {0, 0, 0, 0, 0, 0}
            currentStatus = "TAKE"
        end
        if dialogId == 20322 and title:find("Оружейная%s+комната") then
            local taked = false
            for k, v in ipairs(items) do
                if v[2] ~= 0 and progress[k] < v[2] then
                    progress[k] = progress[k] + 1
                    pInfo.lastWeaponBtn = v[3] -- Запоминаем индекс на случай антифлуда
                    sampSendDialogResponse(dialogId, 1, v[3], '')
                    taked = true
                    return false -- Скрываем мелькание диалога во время автозакупа
                end
            end
            if not taked then   
                currentStatus = "NONE"
                pInfo.lastWeaponBtn = nil
                lastWeaponTake = os.clock()
                sampSendDialogResponse(dialogId, 0, -1, '') -- Закрываем диалог на стороне сервера
                return false
            end
        elseif dialogId == 32700 and title:find("Дополнительно") then
            sampSendDialogResponse(dialogId, 1, 2, '')
            return false
        end
    end
--айди диалога в чат
	sampAddChatMessage("dialog id: "..dialogId.." dialog style: "..style.."", -1)
--автологин
	if pInfo.Autologin and dialogId == 32700 and title:find("Ввод пароля") then
		if text:find('Внимание! Вы ввели неверный пароль!') then
			sampAddChatMessage("[USB]: {FFFFFF}Пароль неверный. Автологин {cc0000}выключен{FFFFFF}.", 0x444444)
			pInfo.Autologin = false
			savecfg()
			sampCloseCurrentDialogWithButton(1)
		else
			sampSendDialogResponse(32700, 1, '', tostring(pInfo.ULogin))
			return false
		end
	end
	--[[lua_thread.create(function()
	if dialogId == 0 then
	wait(50)
	sampCloseCurrentDialogWithButton(1)
	end
	end)]]--
--получение статистики с диалога
 if dialogId == 9901 and checkstats then
        checkstats = false -- МГНОВЕННО выключаем флаг, так как диалог уже пойман!
        local cleanText = text:gsub("{%x%x%x%x%x%x}", "")
        cslvl = cleanText:match("Уровень%s+(%d+)")
        csorg = cleanText:match("Организация%s+(.-)%s+Должность") -- ИСПРАВЛЕНИЕ: (.-) вместо (.*) для более точного поиска без захвата лишнего текста
        csjob = cleanText:match("Должность%s+(%d+)")
        local currentRank = tonumber(csjob) and byrank[tonumber(csjob)] or "Нет"
		local rankNum = tonumber(csjob) or 0
        sampAddChatMessage(string.format("{FFFFFF}Лвл: {ED4C67}%s {FFFFFF}| Организация: {ED4C67}%s {FFFFFF}| Должность: {ED4C67}%s", 
            cslvl or "Не найдено", 
            csorg or "Нет", 
            currentRank), -1)
        pInfo.RankName = currentRank
		pInfo.RankNum = rankNum
        savecfg()
		refreshDialog()
        sampSendDialogResponse(dialogId, 0, -1, "") -- Закрываем диалог на сервере
        return false -- Полностью скрываем диалог от глаз игрока
    end
-- инфа по обновлению
if not isUpdateChecked then
	isUpdateChecked = true
	checkUpdates()
end
--получение складов /gwa
	if dialogId == 32700 and title:find("Склады организаций") then
        -- ЕСЛИ флаг авто-запроса активен, то парсим данные и Скрываем диалог
        if isAutoRequest then
            isAutoRequest = false -- Сразу сбрасываем флаг для следующих проверок
            
            lspd_ammo, sfpd_ammo, lvpd_ammo, fbi_ammo, sfa_ammo, lva_ammo = 0, 0, 0, 0, 0, 0

            for line in text:gmatch("[^\r\n]+") do
                local cleanLine = line:gsub("{%x%x%x%x%x%x}", "")

                if cleanLine:find("Полиция ЛС") then
				local res = cleanLine:match("Полиция ЛС%s+(%d+)%s+из")
				lspd_ammo = tonumber(res) or 0
			elseif cleanLine:find("Полиция СФ") then
				local res = cleanLine:match("Полиция СФ%s+(%d+)%s+из")
				sfpd_ammo = tonumber(res) or 0
			elseif cleanLine:find("Полиция ЛВ") then
				local res = cleanLine:match("Полиция ЛВ%s+(%d+)%s+из")
				lvpd_ammo = tonumber(res) or 0
			elseif cleanLine:find("ФБР") then
				local res = cleanLine:match("ФБР%s+(%d+)%s+из")
				fbi_ammo = tonumber(res) or 0
			elseif cleanLine:find("Армия СФ") then
				local res = cleanLine:match("Армия СФ%s+(%d+)%s+из")
				sfa_ammo = tonumber(res) or 0
			elseif cleanLine:find("Армия ЛВ") then -- НАЧАЛО ИЗМЕНЕНИЙ ДЛЯ ЛВА
				local res = cleanLine:match("Армия ЛВ%s+(%d+)%s+из")
				lva_ammo = tonumber(res) or 0     -- КОНЕЦ ИЗМЕНЕНИЙ ДЛЯ ЛВА
			end
		end
            -- Закрываем диалог на стороне сервера и не даем ему отрисоваться на экране
            sampSendDialogResponse(dialogId, 0, 0, "")
            return false
        else
            -- ЕСЛИ вы открыли диалог сами (флаг авто-запроса выключен), скрипт его просто игнорирует
            -- Диалог откроется в обычном режиме, вы сможете его посмотреть вручную
            return true
        end
    end
	
--автопереодевание
if dialogId == 20298 and title:find("Раздевалка") then
    if os.clock() - (lastFormaChangeTime or 0) >= 2.0 and PLAYER_PED and doesCharExist(PLAYER_PED) then
        lastFormaChangeTime = os.clock()
        sampSendDialogResponse(20298, 1, 0, "") 
    else
        sampSendDialogResponse(20298, 0, -1, "")
    end
    return false
end
--автомаска
    if dialogId == 10411 and pInfo.autoEquipMask then
        pInfo.autoMaskCmd = nil
        sampSendDialogResponse(10411, 1, 10, "")
        lua_thread.create(function()
            local priorityModels = {
                18915, 18912,
                18911, 18916, 18917, 18918, 18919, 18920,
                19036, 19037, 19038,
                18913, 18914
            }
            local gridModels = {}
            for id = 2048, 2300 do
                if sampTextdrawIsExists(id) then
                    local model = sampTextdrawGetModelRotationZoomVehColor(id)
                    if model and model > 0 then
                        gridModels[model] = id
                    end
                end
            end
            local foundId = nil
            for _, targetModel in ipairs(priorityModels) do
                if gridModels[targetModel] then
                    foundId = gridModels[targetModel]
                    break
                end
            end
            sampSendClickTextdraw(foundId or 2168)
        end)
        return false
    end
    if dialogId == 24700 and pInfo.autoEquipMask and title:find("Маска", 1, true) then
        pInfo.autoEquipMask = false
        sampSendDialogResponse(24700, 1, 1, "")
        sampSendClickTextdraw(65535)
        pInfo.autoMaskCmd = "/mask"
        sampSendChat("/mask")
        return false
    end
end

function getSectorInfo(input)
    -- Сценарий 1: Если передали БУКВУ (строку), возвращаем её ЧИСЛОВОЙ НОМЕР (замена checkKV)
    if type(input) == "string" then
        local letter = input:upper() -- Переводим в верхний регистр для поддержки маленьких букв
        for index, val in ipairs(KV_TABLE) do
            if val == letter then
                return index -- Вернет число от 1 до 24
            end
        end
        return nil
    end

    -- Сценарий 2: Если ничего не передали, рассчитываем ТЕКУЩИЙ КВАДРАТ персонажа (замена kvadrat)
    local X, Y, _ = getCharCoordinates(PLAYER_PED)
    
    -- Рассчитываем индексы (границы карты SAMP от 1 до 24)
    local gridX = math.ceil((X + 3000) / 250)
    local gridY = math.ceil((Y * -1 + 3000) / 250)
    
    -- Защита от выхода за границы карты
    gridX = math.max(1, math.min(24, gridX))
    gridY = math.max(1, math.min(24, gridY))
    
    -- Берем готовую букву из таблицы по индексу
    local letterY = KV_TABLE[gridY] or "А"
    
    return letterY .. "-" .. gridX
end