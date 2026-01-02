-- Konfiguration
local URL = "https://chris-co.de/mc/mc.lua" -- FTP → HTTP(S) erreichbar
local TARGET = "startup"

-- Hilfsfunktion zum Löschen alter Version
if fs.exists(TARGET) then
    fs.delete(TARGET)
end

print("Downloading latest version...")

-- Download
local success = shell.run("wget", URL, TARGET)

if not success or not fs.exists(TARGET) then
    print("Download failed!")
    return
end

print("Download successful.")
print("Starting program...")

-- Starten
shell.run(TARGET)
