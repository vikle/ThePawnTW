// Система аукционов для GTASA (с) CC BY-NC 4.0
// Демонстрация работы сервера, не для Production

#define SSCANF_NO_NICE_FEATURES

#include <a_samp>
#include <a_mysql>
#include <streamer>
#include <sscanf2> 
#include <izcmd>

#define MYSQL_HOST "localhost"
#define MYSQL_USER "root"
#define MYSQL_PASS ""      
#define MYSQL_DB "auction_db"

#define MAX_CONTAINERS 50
#define AUCTION_TIME 60000    // 60 секунд для теста

new MySQL: g_SQL;

enum EPlayerData
{
    bool: pLoggedIn,
    pID,
    Float:pPosX,
    Float:pPosY,
    Float:pPosZ,
    Float:pAngle,
    pSkin,
    pMoney
}

new vkPlayerInfo[MAX_PLAYERS][EPlayerData];

enum EContainer
{
    cSpawnID,
    cObjectID,
    Text3D: cLabelID,
    cType[32],
    Float:cPosX,
    Float:cPosY,
    Float:cPosZ,
    cStartPrice,
    cCurrentPrice,
    cHighestBidder[MAX_PLAYER_NAME],
    bool:cActive
}

new gTotalContainers = 0;

new vkContainerInfo[MAX_CONTAINERS][EContainer];
new vkPlayerBid[MAX_PLAYERS][MAX_CONTAINERS];

// Empty Entry Point
main() {}


// Game Mode

public OnGameModeInit()
{
    SetGameModeText("Container Auction");
    ShowNameTags(1);

    g_SQL = mysql_connect(MYSQL_HOST, MYSQL_USER, MYSQL_PASS, MYSQL_DB);
    
    if (mysql_errno(g_SQL) == 0)
        printf("MySQL Connection Successful!");
    else
        printf("MySQL Connection ERROR!");

    return 1;
}

public OnGameModeExit()
{
    mysql_close(g_SQL);
    return 1;
}


// Player Systems

public OnPlayerConnect(playerid)
{
    for (new i = 0; i < MAX_CONTAINERS; i++)
    {
        vkPlayerBid[playerid][i] = 0;
    }

    new name[MAX_PLAYER_NAME];
    GetPlayerName(playerid, name, sizeof(name));
    
    // Деаем запрос в БД на данные игрока

    new query[220];
    mysql_format(g_SQL, query, sizeof(query), 
        "SELECT id, pos_x, pos_y, pos_z, angle, skin, money FROM players WHERE username = '%e' LIMIT 1", 
        name);
    
    mysql_pquery(g_SQL, query, "OnPlayerDataLoaded", "i", playerid);
    return 1;
}

// Загружаем данные игрока из БД
forward OnPlayerDataLoaded(playerid);
public OnPlayerDataLoaded(playerid)
{
    new name[MAX_PLAYER_NAME];
    GetPlayerName(playerid, name, sizeof(name));

    // Если данных нет, то создаем новый профиль
    if (cache_num_rows() == 0)
    {
        SendClientMessage(playerid, 0x00FF00FF, "Creating a new account...");

        new query[300];
        mysql_format(g_SQL, query, sizeof(query), 
            "INSERT INTO players (username, pos_x, pos_y, pos_z, angle, skin, money) \
            VALUES ('%e', 1154.1499, -1769.3466, 16.5938, 270.0, 0, 1000)", name);
        
        mysql_pquery(g_SQL, query, "OnPlayerRegistered", "is", playerid, name);
        return 1;
    }
    
    // Если данные есть, то загружаем их.

    cache_get_value_name_int(0, "id", vkPlayerInfo[playerid][pID]);
    cache_get_value_name_float(0, "pos_x", vkPlayerInfo[playerid][pPosX]);
    cache_get_value_name_float(0, "pos_y", vkPlayerInfo[playerid][pPosY]);
    cache_get_value_name_float(0, "pos_z", vkPlayerInfo[playerid][pPosZ]);
    cache_get_value_name_float(0, "angle", vkPlayerInfo[playerid][pAngle]);
    cache_get_value_name_int(0, "skin", vkPlayerInfo[playerid][pSkin]);
    cache_get_value_name_int(0, "money", vkPlayerInfo[playerid][pMoney]);

    vkPlayerInfo[playerid][pLoggedIn] = true;

    SetSpawnInfo(playerid, 0, vkPlayerInfo[playerid][pSkin],
                 vkPlayerInfo[playerid][pPosX], vkPlayerInfo[playerid][pPosY], vkPlayerInfo[playerid][pPosZ],
                 vkPlayerInfo[playerid][pAngle], 0, 0, 0, 0, 0, 0);

    SpawnPlayer(playerid);
    GivePlayerMoney(playerid, vkPlayerInfo[playerid][pMoney]);

    SendClientMessage(playerid, 0x00FF00FF, "Account loaded successfully!");
    return 1;
}

forward OnPlayerRegistered(playerid, const name[]);
public OnPlayerRegistered(playerid, const name[])
{
    SendClientMessage(playerid, 0x00FF00FF, "Account successfully created!");
    SendClientMessage(playerid, 0x00FF00FF, name);

    vkPlayerInfo[playerid][pLoggedIn] = true;
    vkPlayerInfo[playerid][pPosX] = 1154.1499;
    vkPlayerInfo[playerid][pPosY] = -1769.3466;
    vkPlayerInfo[playerid][pPosZ] = 16.5938;
    vkPlayerInfo[playerid][pAngle] = 270.0;
    vkPlayerInfo[playerid][pSkin] = 0;
    vkPlayerInfo[playerid][pMoney] = 1000;

    SetSpawnInfo(playerid, 0, 0, 1154.1499, -1769.3466, 16.5938, 270.0, 0, 0, 0, 0, 0, 0);
    SpawnPlayer(playerid);
    GivePlayerMoney(playerid, 1000);
    
    return 1;
}

public OnPlayerDisconnect(playerid, reason)
{
    SavePlayerData(playerid);
    return 1;
}

// Сохраняем данные игрока в БД, после выхода
stock SavePlayerData(playerid)
{
    if (!vkPlayerInfo[playerid][pLoggedIn]) return;
    
    new Float:x, Float:y, Float:z, Float:a;
    GetPlayerPos(playerid, x, y, z);
    GetPlayerFacingAngle(playerid, a);
    
    new query[300];
    mysql_format(g_SQL, query, sizeof(query),
        "UPDATE players SET pos_x = %f, pos_y = %f, pos_z = %f, angle = %f, money = %d WHERE id = %d",
        x, y, z, a, GetPlayerMoney(playerid), vkPlayerInfo[playerid][pID]);
    
    mysql_pquery(g_SQL, query);
    
    vkPlayerInfo[playerid][pLoggedIn] = false;
}


// Auction
// Запускаем аукцион
CMD:auc_run(playerid, params[])
{
    LoadAuctionContainersFromDB(playerid);
}

stock LoadAuctionContainersFromDB(playerid)
{
    SendClientMessage(playerid, -1, "LoadAuctionContainersFromDB.");
    
    // Запрос на контйнеры из БД
    new query[] = "SELECT * FROM container_spawns WHERE active = 1 ORDER BY id";
    mysql_pquery(g_SQL, query, "OnAuctionStart", "i", playerid);
}

forward OnAuctionStart(playerid);
public OnAuctionStart(playerid)
{
    new rows = cache_num_rows();
    gTotalContainers = 0;

    new Float:x, Float:y, Float:z;
    GetPlayerPos(playerid, x, y, z);

    SendClientMessage(playerid, -1, "OnAuctionStart. %d, %d, %d", x, y, z);

    for (new i = 0; (i < rows && i < MAX_CONTAINERS); i++)
    {
        cache_get_value_name_int(i, "id", vkContainerInfo[i][cSpawnID]);
        cache_get_value_name(i, "type", vkContainerInfo[i][cType]);
        
        // Контейнеры спавнятся рядом с игроком, чтобы не нужно было их искать.
        new Float:xp = (x + random(20));
        new Float:yp = (y + random(30));
        new Float:zp = (z + 2);

        SendClientMessage(playerid, -1, "OnASpawn. %d, %d, %d", xp, yp, zp);

        vkContainerInfo[i][cPosX] = xp;
        vkContainerInfo[i][cPosY] = yp;
        vkContainerInfo[i][cPosZ] = zp;
        
        cache_get_value_name_int(i, "start_price", vkContainerInfo[i][cStartPrice]);

        vkContainerInfo[i][cObjectID] = CreateDynamicObject(2935, 
            xp, yp, zp, 
            0.0, 0.0, 0.0);

        new label[140];
        format(label, sizeof(label), "{FF9900}AUCTION\n{FFFFFF}Type: {FFFF00}%s\n{FFFFFF}Price: {00FF00}$%d", 
            vkContainerInfo[i][cType], vkContainerInfo[i][cStartPrice]);

        vkContainerInfo[i][cLabelID] = Create3DTextLabel(label, 0xFFFFFFFF, xp, yp, (zp + 1.0), 30.0, 0, 1);
        vkContainerInfo[i][cCurrentPrice] = vkContainerInfo[i][cStartPrice];
        vkContainerInfo[i][cHighestBidder][0] = EOS;
        vkContainerInfo[i][cActive] = true;

        gTotalContainers++;
    }

    SetTimer("OnAuctionEnd", AUCTION_TIME, false);

    printf("[Auction Started] Loaded %d containers", gTotalContainers);
}

// Статус аукциона
CMD:auc_status(playerid, params[])
{
    new str[80];
    format(str, sizeof(str), "Active containers: %d", gTotalContainers);
    SendClientMessage(playerid, -1, str);
    return 1;
}

// Сделать ставку
CMD:auc_bid(playerid, params[])
{
    new containerid;
    new amount;

    if (sscanf(params, "ii", containerid, amount))
    {
        SendClientMessage(playerid, -1, "Usage: /bid [ID] [amount]; Example: /bid 0 15000");
        return 1;
    }

    if (containerid < 0 || containerid >= gTotalContainers || !vkContainerInfo[containerid][cActive])
    {
        SendClientMessage(playerid, -1, "Invalid container ID!");
        return 1;
    }

    if (amount <= vkContainerInfo[containerid][cCurrentPrice])
    {
        SendClientMessage(playerid, -1, "Bid must be higher than current price!");
        return 1;
    }

    if (GetPlayerMoney(playerid) < amount)
    {
        SendClientMessage(playerid, -1, "You don't have enough money!");
        return 1;
    }

    vkContainerInfo[containerid][cCurrentPrice] = amount;
    GetPlayerName(playerid, vkContainerInfo[containerid][cHighestBidder], MAX_PLAYER_NAME);
    vkPlayerBid[playerid][containerid] = amount;

    UpdateContainerLabel(containerid);

    new str[128];
    format(str, sizeof(str), "You bid $%d on container #%d", amount, containerid);
    SendClientMessage(playerid, 0x00FF00FF, str);

    return 1;
}

stock UpdateContainerLabel(containerid)
{
    if (!vkContainerInfo[containerid][cActive]) return;

    new leader[24];
    if (vkContainerInfo[containerid][cHighestBidder][0] != EOS)
    {
        format(leader, sizeof(leader), "%s", vkContainerInfo[containerid][cHighestBidder]);
    }
    else
    {
        leader = "No bids";
    }

    new label[220];
    format(label, sizeof(label), 
        "{FF9900}=== AUCTION ===\n{FFFFFF}Type: {FFFF00}%s\n{FFFFFF}Bid: {00FF00}$%d\n{FFFFFF}Leader: {FFFF00}%s", 
        vkContainerInfo[containerid][cType],
        vkContainerInfo[containerid][cCurrentPrice],
        leader);

    Update3DTextLabelText(vkContainerInfo[containerid][cLabelID], 0xFFFFFFFF, label);
}

forward OnAuctionEnd();
public OnAuctionEnd()
{
    new rows = cache_num_rows();
    
    for (new i = 0; (i < rows && i < MAX_CONTAINERS); i++)
    {
        EndAuctionForContainer(i);
    }
}

stock EndAuctionForContainer(containerid)
{
    if (!vkContainerInfo[containerid][cActive]) return;
    vkContainerInfo[containerid][cActive] = false;
    DetermineAndGivePrize(containerid);
}

stock DetermineAndGivePrize(containerid)
{
    new total_bids = 0;

    for (new i = 0; i < MAX_PLAYERS; i++)
    {
        if (!IsPlayerOnlineAndHasBid(i, containerid)) continue;
        total_bids += vkPlayerBid[i][containerid];
    }

    if (total_bids == 0)
    {
        SendClientMessageToAll(-1, "Auction ended with no bids.");
        DestroyContainer(containerid);
        return;
    }

    new sum = 0;
    new chance = (1 + random(total_bids));
    new winner_id = INVALID_PLAYER_ID;

    for (new i = 0; i < MAX_PLAYERS; i++)
    {
        if (!IsPlayerOnlineAndHasBid(i, containerid)) continue;

        sum += vkPlayerBid[i][containerid];
        if (chance > sum) continue;

        winner_id = i;
        break;
    }

    if (winner_id != INVALID_PLAYER_ID)
    {
        GivePrizeToPlayer(winner_id, containerid);
    }

    DestroyContainer(containerid);
}

stock IsPlayerOnlineAndHasBid(playerid, containerid)
{
    return (IsPlayerConnected(playerid) && vkPlayerBid[playerid][containerid] > 0);
}

stock GivePrizeToPlayer(playerid, containerid)
{
    new type[32];
    strmid(type, vkContainerInfo[containerid][cType], 0, 32);

    new query[200];
    mysql_format(g_SQL, query, sizeof(query), 
        "SELECT item_name, amount, is_money FROM container_loot WHERE container_type = '%e' ORDER BY RAND() LIMIT 1", type);

    mysql_pquery(g_SQL, query, "OnPrizeGiven", "ii", playerid, containerid);
}

forward OnPrizeGiven(playerid, containerid);
public OnPrizeGiven(playerid, containerid)
{
    if (cache_num_rows() == 0) 
    {
        SendClientMessage(playerid, -1, "Prize not found.");
        return;
    }

    new item[64];
    new amount;
    new is_money;

    cache_get_value_name(0, "item_name", item);
    cache_get_value_name_int(0, "amount", amount);
    cache_get_value_name_int(0, "is_money", is_money);

    new str[128];

    if (is_money)
    {
        GivePlayerMoney(playerid, amount);
        format(str, sizeof(str), "{00FF00}You won $%d from the container!", amount);
    }
    else
    {
        format(str, sizeof(str), "{00FF00}You won: {FFFFFF}%s", item);
    }

    SendClientMessage(playerid, -1, str);
}

stock DestroyContainer(containerid)
{
    DestroyDynamicObject(vkContainerInfo[containerid][cObjectID]);
    Delete3DTextLabel(vkContainerInfo[containerid][cLabelID]);
}

// (с) vk Только для некоммерческих и учебных проектов.
//        Любое использование данного кода в коммерческих целях ЗАПРЕЩЕНО и будет преследоваться по закону.