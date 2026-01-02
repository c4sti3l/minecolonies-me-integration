-- Config
local meBridgeSide = "right"        -- Side where the RS Bridge is connected
local colonyIntegratorSide = "left" -- Side where the Colony Integrator is connected
local storageSide = "back"          -- Side where the Storage is connected
local monitorSide = "top"           -- Side where the Monitor is connected
local logFile = "warehouse.log"   -- Name of the log file


log = fs.open(logFile, "w")
print("\nInitializing starting at", textutils.formatTime(os.time(), false) .. " (" .. os.time() ..").")
log.write("\nInitializing starting at", textutils.formatTime(os.time(), false) .. " (" .. os.time() ..").")

-- Initialize Monitor
-- A future update may allow for multiple monitors. This would allow one
-- monitor to be used for logging and another to be used for work requests.
local monitor = peripheral.find("monitor")
if not monitor then error("Monitor not found.") end
monitor.setTextScale(0.5)
monitor.clear()
monitor.setCursorPos(1, 1)
monitor.setCursorBlink(false)
print("Monitor initialized.")

-- Initialize RS Bridge
local bridge = peripheral.wrap(meBridgeSide)
if not bridge then error("ME Bridge not found.") end
print("ME Bridge initialized.")

-- Initialize Colony Integrator
local colony = peripheral.wrap(colonyIntegratorSide)
if not colony then error("Colony Integrator not found.") end
if not colony.isInColony then error("Colony Integrator is not in a colony.") end
print("Colony Integrator initialized.")



workRequests = colony.getRequests()
log.write(textutils.serialize(workRequests, { allow_repetitions = true }))


----------------------------------------------------------------------------
-- FUNCTIONS
----------------------------------------------------------------------------

-- Prints to the screen one row after another, scrolling the screen when
-- reaching the bottom. Acts as a normal display where text is printed in
-- a standard way. Long lines are not wrapped and newlines are printed as
-- spaces, both to be addressed in a future update.
-- NOTE: No longer used in this program.
function mPrintScrollable(mon, ...)
    w, h = mon.getSize()
    x, y = mon.getCursorPos()

    -- Blink the cursor like a normal display.
    mon.setCursorBlink(true)

    -- For multiple strings, append them with a space between each.
    for i = 2, #arg do t = t.." "..arg[i] end
    mon.write(arg[1])
    if y >= h then
        mon.scroll(1)
        mon.setCursorPos(1, y)
    else
        mon.setCursorPos(1, y+1)
    end
end

-- Prints strings left, centered, or right justified at a specific row and
-- specific foreground/background color.
function mPrintRowJustified(mon, y, pos, text, ...)
    local w, h = mon.getSize()
    local fg = mon.getTextColor()
    local bg = mon.getBackgroundColor()

    local args = { ... }

    local x = 1
    if pos == "center" then
        x = math.floor((w - #text) / 2) + 1
    elseif pos == "right" then
        x = w - #text + 1
    end

    if args[1] then mon.setTextColor(args[1]) end
    if args[2] then mon.setBackgroundColor(args[2]) end

    mon.setCursorPos(x, y)
    mon.write(text)

    mon.setTextColor(fg)
    mon.setBackgroundColor(bg)
end

-- Utility function that returns true if the provided character is a digit.
-- Yes, this is a hack and there are better ways to do this.  Clearly.
function isdigit(c)
    if c == "0" then return true end
    if c == "1" then return true end
    if c == "2" then return true end
    if c == "3" then return true end
    if c == "4" then return true end
    if c == "5" then return true end
    if c == "6" then return true end
    if c == "7" then return true end
    if c == "8" then return true end
    if c == "9" then return true end
    return false
end

-- Utility function that displays current time and remaining time on timer.
-- For time of day, yellow is day, orange is sunset/sunrise, and red is night.
-- The countdown timer is orange over 15s, yellow under 15s, and red under 5s.
-- At night, the countdown timer is red and shows PAUSED insted of a time.
function displayTimer(mon, t)
    now = os.time()

    cycle = "day"
    cycle_color = colors.orange
    if now >= 4 and now < 6 then
        cycle = "sunrise"
        cycle_color = colors.orange
    elseif now >= 6 and now < 18 then
        cycle = "day"
        cycle_color = colors.yellow
    elseif now >= 18 and now < 19.5 then
        cycle = "sunset"
        cycle_color = colors.orange
    elseif now >= 19.5 or now < 5 then
        cycle = "night"
        cycle_color = colors.red
    end

    timer_color = colors.orange
    if t < 15 then timer_color = colors.yellow end
    if t < 5 then timer_color = colors.red end

    mPrintRowJustified(mon, 1, "left", string.format("Time: %s [%s]    ", textutils.formatTime(now, false), cycle), cycle_color)
    if cycle ~= "night" then mPrintRowJustified(mon, 1, "right", string.format("    Remaining: %ss", t), timer_color)
    else mPrintRowJustified(mon, 1, "right", "    Remaining: PAUSED", colors.red) end
end


-- *********************************************************************************************************************************
-- *********************************************************************************************************************************
-- *********************************************************************************************************************************

-- Scan all open work requests from the Warehouse and attempt to satisfy those
-- requests.  Display all activity on the monitor, including time of day and the
-- countdown timer before next scan.  This function is not called at night to
-- save on some ticks, as the colonists are in bed anyways.  Items in red mean
-- work order can't be satisfied by Refined Storage (lack of pattern or lack of
-- required crafting ingredients).  Yellow means order partially filled and a
-- crafting job was scheduled for the rest.  Green means order fully filled.
-- Blue means the Player needs to manually fill the work order.  This includes
-- equipment (Tools of Class), NBT items like armor, weapons and tools, as well
-- as generic requests ike Compostables, Fuel, Food, Flowers, etc.
function scanWorkRequests(mon, me, chest)
    -- Before we do anything, prep the log file for this scan.
    -- The log file is truncated each time this function is called.
    local log = fs.open(logFile, "w")
    print("\nScan starting at", textutils.formatTime(os.time(), false) .. " (" .. os.time() ..").")
    log.write("\nScan starting at", textutils.formatTime(os.time(), false) .. " (" .. os.time() ..").")

    -- We want to keep three different lists so that they can be
    -- displayed on the monitor in a more intelligent way.  The first
    -- list is for the Builder requests.  The second list is for the
    -- non-Builder requests.  The third list is for any armor, tools
    -- and weapons requested by the colonists.
    builder_list = {}
    nonbuilder_list = {}
    equipment_list = {}

    -- Scan RS for all items in its network. Ignore items with NBT data.
    -- If a Builder needs any items with NBT data, this function will need
    -- to be updated to not ignore those items.
    items = me.getItems()
    item_array = {}
    for index, item in ipairs(items) do
        if not item.nbt then
            item_array[item.name] = item.amount
        end
    end

    -- Scan the Warehouse for all open work requests. For each item, try to
    -- provide as much as possible from RS, then craft whatever is needed
    -- after that. Green means item was provided entirely. Yellow means item
    -- is being crafted. Red means item is missing crafting recipe.
    workRequests = colony.getRequests()
    log.write(textutils.serialize(workRequests, { allow_repetitions = true }))


    for w in pairs(workRequests) do
        local name          = workRequests[w].name
        local item          = workRequests[w].items[1].name
        local target        = workRequests[w].target
        local desc          = workRequests[w].desc
        local needed        = workRequests[w].count
        local fingerprint   = workRequests[w].items[1].fingerprint

        provided = 0

        target_words = {}
        target_length = 0
        for word in target:gmatch("%S+") do
            table.insert(target_words, word)
            target_length = target_length + 1
        end

        if target_length >= 3 then target_name = target_words[target_length-2] .. " " .. target_words[target_length]
        else target_name = target end

        target_type = ""
        target_count = 1
        repeat
            if target_type ~= "" then target_type = target_type .. " " end
            target_type = target_type .. target_words[target_count]
            target_count = target_count + 1
        until target_count > target_length - 3

        useME = 1
        if string.find(desc, "Tool of class") then useME = 0 end
        if string.find(name, "Hoe") then useME = 0 end
        if string.find(name, "Shovel") then useME = 0 end
        if string.find(name, "Axe") then useME = 0 end
        if string.find(name, "Pickaxe") then useME = 0 end
        if string.find(name, "Bow") then useME = 0 end
        if string.find(name, "Sword") then useME = 0 end
        if string.find(name, "Shield") then useME = 0 end
        if string.find(name, "Helmet") then useME = 0 end
        if string.find(name, "Leather Cap") then useME = 0 end
        if string.find(name, "Chestplate") then useME = 0 end
        if string.find(name, "Tunic") then useME = 0 end
        if string.find(name, "Pants") then useME = 0 end
        if string.find(name, "Leggings") then useME = 0 end
        if string.find(name, "Boots") then useME = 0 end
        if name == "Rallying Banner" then useME = 0 end --bugged in alpha versions
        if name == "Crafter" then useME = 0 end
        if name == "Compostable" then useME = 0 end
        if name == "Fertilizer" then useME = 0 end
        if name == "Flowers" then useME = 0 end
        if name == "Food" then useME = 0 end
        if name == "Fuel" then useME = 0 end
        if name == "Smeltable Ore" then useME = 0 end
        if name == "Stack List" then useME = 0 end

        color = colors.blue
        status = ""

-- #####################################################################################################
--        Export and/or craft the item if possible.
-- #####################################################################################################


            print("[~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~]")
            print("[item]", item)
            print("[name]", name)
            print("[needed]", needed)

            local isCrafted = false
            local itemInformation = bridge.getItem({ fingerprint = fingerprint, count = needed })
--             print(textutils.serialize(itemInformation, { allow_repetitions = true }))

            if itemInformation ~= nil then
                if itemInformation.isCraftable and itemInformation.count < needed then
                    print(string.format(
                        "Crafting %s needed: %s, existing: %s, to-craft: %s",
                        name,
                        needed,
                        itemInformation.count,
                        needed - itemInformation.count
                    ))
                    log.write(string.format(
                        "Crafting %s needed: %s, existing: %s, to-craft: %s",
                        name,
                        needed,
                        itemInformation.count,
                        needed - itemInformation.count
                    ))
                    bridge.craftItem({ fingerprint = fingerprint, count = needed - itemInformation.count })
                end

                local moved = bridge.exportItem({ fingerprint = fingerprint, count = needed }, storageSide)
            end



            if moved == nil then
                print("Export failed (nil)")
                status = "Export failed"
                color = colors.red
            elseif moved == 0 then
                print("Nothing exported")
                status ="Not found"
                color = colors.orange
            elseif moved < needed then
                print("Partial export:", moved, "of", needed)
                status = "Partial export"
                color = colors.yellow
                break
            else
                print("Export successful:", moved)
                status = "Export success"
                color = colors.lime
                break
            end
-- #####################################################################################################
-- #####################################################################################################

        if string.find(desc, "of class") then
            level = "Any Level"
            if string.find(desc, "with maximal level:Leather") then level = "Leather" end
            if string.find(desc, "with maximal level:Gold") then level = "Gold" end
            if string.find(desc, "with maximal level:Chain") then level = "Chain" end
            if string.find(desc, "with maximal level:Wood or Gold") then level = "Wood or Gold" end
            if string.find(desc, "with maximal level:Stone") then level = "Stone" end
            if string.find(desc, "with maximal level:Iron") then level = "Iron" end
            if string.find(desc, "with maximal level:Diamond") then level = "Diamond" end
            new_name = level .. " " .. name
            if level == "Any Level" then new_name = name .. " of any level" end
            new_target = target_type .. " " .. target_name
            equipment = { name=new_name, target=new_target, needed=needed, provided=provided, color=color, status=status}
            table.insert(equipment_list, equipment)
        elseif string.find(target, "Builder") then
            builder = { name=name, item=item, target=target_name, needed=needed, provided=provided, color=color, status=status }
            table.insert(builder_list, builder)
        else
            new_target = target_type .. " " .. target_name
            if target_length < 3 then
                new_target = target
            end
            nonbuilder = { name=name, target=new_target, needed=needed, provided=provided, color=color, status=status }
            table.insert(nonbuilder_list, nonbuilder)
        end
    end

    -- Show the various lists on the attached monitor.
    row = 3
    mon.clear()

    header_shown = 0
    for e in pairs(equipment_list) do
        equipment = equipment_list[e]
        if header_shown == 0 then
            mPrintRowJustified(mon, row, "center", "   Equipment   ", colors.blue, colors.white)
            header_shown = 1
            row = row + 1
        end
        text = string.format("%d %s (%s)", equipment.needed, equipment.name, equipment.status)
        mPrintRowJustified(mon, row, "left", text, equipment.color)
        mPrintRowJustified(mon, row, "right", " " .. equipment.target, equipment.color)
        row = row + 1
    end

    header_shown = 0
    for b in pairs(builder_list) do
        builder = builder_list[b]
        if header_shown == 0 then
            if row > 1 then row = row + 1 end
            mPrintRowJustified(mon, row, "center", "   Builder Requests   ",colors.red, colors.white)
            header_shown = 1
            row = row + 1
        end
        text = string.format("%d/%s (%s)", builder.provided, builder.name, builder.status)
        mPrintRowJustified(mon, row, "left", text, builder.color)
        mPrintRowJustified(mon, row, "right", " " .. builder.target, builder.color)
        row = row + 1
    end

    header_shown = 0
    for n in pairs(nonbuilder_list) do
        nonbuilder = nonbuilder_list[n]
        if header_shown == 0 then
            if row > 1 then row = row + 1 end
            mPrintRowJustified(mon, row, "center", "   Nonbuilder Requests   ", colors.blue, colors.white)
            header_shown = 1
            row = row + 1
        end
        text = string.format("%d %s (%s)", nonbuilder.needed, nonbuilder.name, nonbuilder.status)
        if isdigit(nonbuilder.name:sub(1,1)) then
            text = string.format("%d/%s", nonbuilder.provided, nonbuilder.name)
        end
        mPrintRowJustified(mon, row, "left", text, nonbuilder.color)
        mPrintRowJustified(mon, row, "right", " " .. nonbuilder.target, nonbuilder.color)
        row = row + 1
    end

    if row == 3 then mPrintRowJustified(mon, row, "center", "No Open Requests") end
    print("Scan completed at", textutils.formatTime(os.time(), false) .. " (" .. os.time() ..").")
    log.close()
end

-- *********************************************************************************************************************************
-- *********************************************************************************************************************************
-- *********************************************************************************************************************************


----------------------------------------------------------------------------
-- MAIN
----------------------------------------------------------------------------

-- Scan for requests periodically. This will catch any updates that were
-- triggered from the previous scan. Right-clicking on the monitor will
-- trigger an immediate scan and reset the timer. Unfortunately, there is
-- no way to capture left-clicks on the monitor.
local time_between_runs = 30
local current_run = time_between_runs
scanWorkRequests(monitor, bridge, storage)
displayTimer(monitor, current_run)
local TIMER = os.startTimer(1)

while true do
    local e = {os.pullEvent()}
    if e[1] == "timer" and e[2] == TIMER then
        now = os.time()
        if now >= 5 and now < 19.5 then
            current_run = current_run - 1
            if current_run <= 0 then
                scanWorkRequests(monitor, bridge, storage)
                current_run = time_between_runs
            end
        end
        displayTimer(monitor, current_run)
        TIMER = os.startTimer(1)
    elseif e[1] == "monitor_touch" then
        os.cancelTimer(TIMER)
        scanWorkRequests(monitor, bridge, storage)
        current_run = time_between_runs
        displayTimer(monitor, current_run)
        TIMER = os.startTimer(1)
    end
end
