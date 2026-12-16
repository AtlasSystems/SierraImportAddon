--[[
JsonParser.lua

Usage:

    The function ParseJSON (jsonString) accepts a
    string representation of a JSON object or array
    and returns the object or array as a Lua table
    with the same structure. Individual properties
    can be referenced using either the dot notation
    or the array notation.

Notes:

    All null values in the original JSON stream will
    be stored in the output table as JsonParser.NIL.
    This is a necessary convention, because Lua
    tables cannot store nil values and it may be
    desirable to have a stored null value versus
    not having the key present.

Requires:

    Newtonsoft.Json
--]]

luanet.load_assembly("System")
luanet.load_assembly("Newtonsoft.Json")
luanet.load_assembly("log4net")

JsonParser = {}
JsonParser.__index = JsonParser
JsonParser.NIL = {}

JsonParser.Types = {}
JsonParser.Types["StringReader"] = luanet.import_type("System.IO.StringReader")
JsonParser.Types["JsonToken"] = luanet.import_type("Newtonsoft.Json.JsonToken")
JsonParser.Types["JsonTextReader"] = luanet.import_type("Newtonsoft.Json.JsonTextReader")

JsonParser.rootLogger = "AtlasSystems.Addons.SierraServerAddon"
JsonParser.Log = luanet.import_type("log4net.LogManager").GetLogger(JsonParser.rootLogger)


function JsonParser:ParseJSON (jsonString)
    --[[
        Parses an input JSON string and outputs a
        lua table representation of the contained
        JSON data. JSON properties that contain
        null will be represented as JsonParser.NIL.

        Supports nested objects and arrays.
    ]]
    
    local stringReader = JsonParser.Types["StringReader"](jsonString)
    local reader = JsonParser.Types["JsonTextReader"](stringReader)

    local outputTable = ""

    if (reader:Read()) then
        if (reader.TokenType == JsonParser.Types["JsonToken"].StartObject) then
            outputTable = JsonParser:BuildFromJsonObject(reader)
        elseif (reader.TokenType == JsonParser.Types["JsonToken"].StartArray) then
            outputTable = JsonParser:BuildFromJsonArray(reader)
        elseif (jsonString == nil) then
            outputTable = ""
        else
            outputTable = jsonString
        end
    end

    return outputTable
end


function JsonParser:BuildFromJsonObject (reader)
    --[[
        Uses the provided JsonTextReader to build a lua table
        from a JSON object. Not meant to be called from outside
        this module.
    ]]

    local array = {}

    while (reader:Read()) do

        if (reader.TokenType == JsonParser.Types["JsonToken"].EndObject) then 
            return array
        end

        if (reader.TokenType == JsonParser.Types["JsonToken"].PropertyName) then
            local propertyName = reader.Value

            if (reader:Read()) then

                if (reader.TokenType == JsonParser.Types["JsonToken"].StartObject) then
                    array[propertyName] = JsonParser:BuildFromJsonObject(reader)
                elseif (reader.TokenType == JsonParser.Types["JsonToken"].StartArray) then
                    array[propertyName] = JsonParser:BuildFromJsonArray(reader)
                elseif (reader.Value == nil) then
                    array[propertyName] = JsonParser.NIL
                else
                    array[propertyName] = reader.Value
                end

            end
        end
    end

    return array
end


function JsonParser:BuildFromJsonArray (reader)
    --[[
        Uses the provided JsonTextReader to build a lua table
        from a JSON array. Not meant to be called from outside
        this module.
    ]]

    local array = {}

    while (reader:Read()) do

        if (reader.TokenType == JsonParser.Types["JsonToken"].EndArray) then
            return array    
        elseif (reader.TokenType == JsonParser.Types["JsonToken"].StartArray) then
            table.insert(array, JsonParser:BuildFromJsonArray(reader))
        elseif (reader.TokenType == JsonParser.Types["JsonToken"].StartObject) then
            table.insert(array, JsonParser:BuildFromJsonObject(reader))
        elseif (reader.Value == nil) then
            table.insert(array, JsonParser.NIL)
        else
            table.insert(array, reader.Value)
        end
    end

    return array
end

--[[
Utilities

Usage:
    This section contains useful functions for
    the rest of the solution

]]

Utility = {}
Utility.__index = Utility

function Utility.Trim(s)
    return (s:gsub("^%s*(.-)%s*$", "%1"));
end

--[[
SierraApi.lua

Usage:

    This file contains the SierraApi class,
    which contains methods related to interacting
    with the Sierra V3 API.

Requires:

    Requires the Atlas Systems functionality: JsonParser.lua

]]


luanet.load_assembly("System")
luanet.load_assembly("log4net")


SierraApi = {}
SierraApi.__index = SierraApi


SierraApi.Types = {}
SierraApi.Types["Convert"] = luanet.import_type("System.Convert")
SierraApi.Types["Encoding"] = luanet.import_type("System.Text.Encoding")
SierraApi.Types["WebClient"] = luanet.import_type("System.Net.WebClient")
SierraApi.Types["NameValueCollection"] = luanet.import_type("System.Collections.Specialized.NameValueCollection")
SierraApi.Types["System.Type"] = luanet.import_type("System.Type")
SierraApi.Types["StreamReader"] = luanet.import_type("System.IO.StreamReader");
SierraApi.Types["System.Type"] = luanet.import_type("System.Type");
SierraApi.Types["System.Array"] = luanet.import_type("System.Array");
SierraApi.Types["System.Reflection.Assembly"] = luanet.import_type("System.Reflection.Assembly");

local Base64Converter = SierraApi.Types["System.Reflection.Assembly"].LoadFile(AddonInfo.Directory .. "\\Base64Converter.dll"):GetType("Base64Converter.Base64Converter");

SierraApi.UrlSuffixes = {}
SierraApi.UrlSuffixes.Token = "/token"
SierraApi.UrlSuffixes.ItemsQueryItemFields = "?fields=default,fixedFields,varFields"
SierraApi.UrlSuffixes.ItemsBibIds = "/items?bibIds=%s&fields=default,fixedFields,varFields&limit=%d&offset=%d"
SierraApi.UrlSuffixes.Bib = "/bibs/%s?fields=id"

-- Items per request. GetItems explains the paging.
SierraApi.ItemsPageSize = 50
-- Stops the paging loop if a server never returns a short page.
SierraApi.MaxItemsPages = 100


SierraApi.ApiEndpoints = {
    --[[
        Enumeration for determining
        the API that was used when
        formatting error messages.

        API endpoints that are not
        yet needed have not been
        added.
    ]]

    info       = 0,
    items      = 1,
    itemsQuery = 2
}


SierraApi.rootLogger = "AtlasSystems.Addons.SierraServerAddon"
SierraApi.Log = luanet.import_type("log4net.LogManager").GetLogger(SierraApi.rootLogger)


function SierraApi:Create(apiUrl, userAgent)
    --[[
        Initializes a SierraApi object.
    ]]

    if (not type(apiUrl) == "string") or apiUrl == "" then
        error({ Message = "Cannot initialize Sierra API web client without an API URL." })
    end

    SierraApi.Log:DebugFormat("Initializing SierraApi Client with URL: {0}", apiUrl)

    local sierraApi = {}
    setmetatable(sierraApi, SierraApi)

    -- Strips off the last / if one is present
    if (string.sub(apiUrl, -1) == "/") then 
        apiUrl = string.sub(apiUrl, 1, -2)
    end

    sierraApi.ApiUrl = apiUrl
    sierraApi.AccessToken = ""
    sierraApi.UserAgent = userAgent or false

    return sierraApi
end


function SierraApi:UpdateAccessToken(clientKey, clientSecret)
    --[[
        Retrieves and stores the access_token
        under self.AccessToken. Also returns
        the access_token.
    ]]

    local accessToken = self:GetAccessToken(clientKey, clientSecret)
    SierraApi.Log:Debug("Updated Access Token: [REDACTED]")
    self.AccessToken = accessToken
    return accessToken
end


function SierraApi:GetAccessToken (clientKey, clientSecret)
    --[[
        Returns only the access_token from the 
        /token API response.
    ]]

    return self:GetAccessTokenResponse(clientKey, clientSecret).access_token
end


function SierraApi:GetAccessTokenResponse (clientKey, clientSecret)
    --[[
        Parses the JSON response from the Sierra 
        /token API and returns the response as a
        Lua table.

        Output:
        {
            access_token = <string>,
            token_type = <string>,
            expires_in = <int>
        }
    ]]

    if (not type(clientKey) == "string") or clientKey == "" then
        error({ Message = "Client Key must be a non-empty string." })

    elseif (not type(clientSecret) == "string") or clientSecret == "" then
        error({ Message = "Client Secret must be a non-empty string." })

    end


    SierraApi.Log:Info("Getting Client Credentials")

    local credentialWebClient = SierraApi.Types["WebClient"]()
    local encodedKeyAndSecret = SierraApi:Base64Encode(
        string.format("%s:%s", clientKey, clientSecret)
    )
    local authTokenUrl = self.ApiUrl .. SierraApi.UrlSuffixes.Token
    local uploadMethod = "POST"
    local uploadBody = "grant_type=client_credentials"

    credentialWebClient.Headers:Clear()
    credentialWebClient.Headers:Add("Authorization", "Basic " .. encodedKeyAndSecret)
    credentialWebClient.Headers:Add("Content-Type", "application/x-www-form-urlencoded")


    local authUploadSuccess, authUploadResult = pcall(function()
        SierraApi.Log:Debug("Encoded Client Key and Secret: [REDACTED]")
        SierraApi.Log:DebugFormat("Posting to URL: {0}", authTokenUrl)
        return credentialWebClient:UploadString(authTokenUrl, uploadMethod, uploadBody)
    end)

    credentialWebClient:Dispose();

    if (not authUploadSuccess) then
        SierraApi.Log:Warn("Failure occurred while obtaining access token.")
        error(authUploadResult)
    else
        SierraApi.Log:Debug("Access Token Response: [REDACTED]")
    end


    local parsedAuthResult = JsonParser:ParseJSON(authUploadResult)

    if parsedAuthResult.code and not parsedAuthResult.access_token then

        local message = "Bad authorization result returned from Sierra authorization."

        SierraApi.Log:Warn(message)

        if parsedAuthResult.name then
            SierraApi.Log:WarnFormat("Auth Response Name: {0}", parsedAuthResult.name)
            message = message .. string.format(" (Name: %s)", parsedAuthResult.name)
        end

        if parsedAuthResult.description then
            SierraApi.Log:WarnFormat("Auth Response Desc: {0}", parsedAuthResult.description)
            message = message .. string.format(" (Description: %s)", parsedAuthResult.description)
        end

        error({ Code = parsedAuthResult.code or -1, Message = message })
    end

    return parsedAuthResult 
end

function SierraApi:GetItems (bibId, volume, exact, maxMatches)
    --[[
        Uses Sierra's /items API to get all of
        the items that match the specified bibId
        and volume.

        Requires a bibId.

        exact is a boolean value that will determine whether
        or not to match the string exactly.

        Note:
            ItemMatchesVolume decides if each item matches.

            Sierra returns items in pages, so this method
            requests pages until it has every item on the bib.
            If any request fails, it raises an error instead of
            matching against only part of the bib's items.

            maxMatches is optional. If given, paging stops as soon
            as that many items match.

            Also returns the number of Sierra items it checked.
            0 means Sierra has no items for the bibId.
    ]]

    if (not type(bibId) == "string") or bibId == "" then
        error({ Message = "bibId must be a non-empty string" });
    end

    SierraApi.Log:Info("Getting Items using Sierra Items API")
    SierraApi.Log:DebugFormat("Item bibId : \"{0}\"", bibId)
    SierraApi.Log:DebugFormat("Item volume: \"{0}\"", volume)

    local matchingItems = {};

    for offset = 0, (SierraApi.MaxItemsPages - 1) * SierraApi.ItemsPageSize, SierraApi.ItemsPageSize do
        local entries = self:GetItemsPage(bibId, offset)
        local checkedCount = offset + #entries

        for i_entry, v_entry in ipairs(entries) do
            if SierraApi:ItemMatchesVolume(v_entry, volume, exact) then
                table.insert(matchingItems, v_entry)
            end
        end

        if #entries < SierraApi.ItemsPageSize then
            SierraApi.Log:DebugFormat("Checked all {0} Sierra items for bibId {1}.", checkedCount, bibId)
            return matchingItems, checkedCount
        end

        if maxMatches and #matchingItems >= maxMatches then
            SierraApi.Log:DebugFormat("Found {0} matching items in the first {1} Sierra items for bibId {2}. Stopped paging.",
                #matchingItems, checkedCount, bibId)
            return matchingItems, checkedCount
        end
    end

    error({ Message = string.format(
        "Bib %s has more than %d Sierra items. The addon stopped before it checked all of them.",
        bibId, SierraApi.ItemsPageSize * SierraApi.MaxItemsPages) })
end


function SierraApi:GetItemsPage (bibId, offset)
    --[[
        Requests one page of a bib's items from Sierra's
        /items API and returns the page's entries.

        A "not found" response means there are no items at
        this offset, so it returns an empty list. Any other
        failure raises an error.
    ]]

    local queryUrl = self.ApiUrl .. string.format(
        SierraApi.UrlSuffixes.ItemsBibIds, bibId, SierraApi.ItemsPageSize, offset)

    SierraApi.Log:DebugFormat("Getting item data using API url: {0}", queryUrl)

    local webClient = self:BuildItemsWebClient();
    local querySucceeded, queryResult = pcall(function()
        return webClient:DownloadString(queryUrl)
    end)

    webClient:Dispose();

    if not querySucceeded then
        local statusCode = SierraApi:GetHttpStatusCode(queryResult)
        if statusCode == 404 then
            SierraApi.Log:DebugFormat("Sierra returned \"not found\" for url: {0}. Treating it as no items.", queryUrl)
            return {}
        end

        SierraApi.Log:ErrorFormat("Unsuccessful Items API call (HTTP status: {0}) using url: {1}", tostring(statusCode or "none"), queryUrl);
        local errorMessage = SierraApi:HandleUploadError(queryResult);
        error({ Message = "The request to the Sierra Items API failed. " .. tostring(errorMessage) })
    end

    SierraApi.Log:DebugFormat("Sierra Items API Response: {0}", queryResult)
    local parsedResult = JsonParser:ParseJSON(queryResult)

    return parsedResult.entries or {}
end


function SierraApi:BibExists (bibId)
    --[[
        Returns true if Sierra has a bib record with this
        number, and false if Sierra answers "not found".

        If Sierra gives any other answer, for example because
        the API key cannot read bibs, it logs a warning and
        returns false.
    ]]

    local queryUrl = self.ApiUrl .. string.format(SierraApi.UrlSuffixes.Bib, bibId)

    SierraApi.Log:DebugFormat("Checking if the bib exists using API url: {0}", queryUrl)

    local webClient = self:BuildItemsWebClient();
    local querySucceeded, queryResult = pcall(function()
        return webClient:DownloadString(queryUrl)
    end)

    webClient:Dispose();

    if querySucceeded then
        return true
    end

    local statusCode = SierraApi:GetHttpStatusCode(queryResult)
    if statusCode ~= 404 then
        SierraApi.Log:WarnFormat(
            "Could not check if bib {0} exists in Sierra (HTTP status: {1}). The API key may not have permission to read bibs. {2}",
            bibId, tostring(statusCode or "none"), tostring(SierraApi:HandleUploadError(queryResult)))
    end

    return false
end


function SierraApi:ItemMatchesVolume (itemRecord, volume, exact)
    --[[
        Returns true if the Sierra item's volume (varField "v")
        matches the transaction's volume. The comparison
        ignores capitalization, so "Box 166" matches "box 166".
    ]]

    local entryId = itemRecord.id or ""
    local itemVolume = SierraApi:GetVarFieldValue(itemRecord, "v")

    if not IsNilOrBlank(itemVolume) and not IsNilOrBlank(volume) then
        if exact then
            if Utility.Trim(volume):lower() == Utility.Trim(itemVolume):lower() then
                SierraApi.Log:DebugFormat("Sierra item record \"{0}\" matches specified bibId and volume (exact).", entryId);
                return true
            end
        elseif FindVolume(volume, itemVolume) then
            SierraApi.Log:DebugFormat("Sierra item record \"{0}\" matches specified bibId and volume (substring).", entryId);
            return true
        end
    elseif IsNilOrBlank(volume) and IsNilOrBlank(itemVolume) then
        SierraApi.Log:DebugFormat("Sierra item record \"{0}\" matches specified bibId.", entryId);
        return true
    end

    return false
end


function SierraApi:GetHttpStatusCode (returnedError)
    --[[
        Returns the HTTP status code of a failed WebClient
        request as a number, or nil if the error has no
        HTTP response. Like HandleUploadError, it checks every
        inner exception for the web response.
    ]]

    local success, statusCode = pcall(function()
        local exception = returnedError.InnerException
        while exception do
            local response = exception.Response
            if response and response ~= "Response" then
                return SierraApi.Types["Convert"].ToInt32(response.StatusCode)
            end
            exception = exception.InnerException
        end
    end)

    if success then
        return statusCode
    end
end

function SierraApi:GetVarFieldValue (itemRecord, varField, subField)
    --[[
        Gets the value of a particular varField
        from a particular item record. Can grab
        the varField's subField if a subField tag
        is supplied and is present in the item
        record.

        subField is not required.

        Returns single values.

        Returns nil if no content is found for the
        supplied query information.
    ]]

    if not type(varField) == "string" then
        error({ Message = "varField argument must be a string" })

    elseif not itemRecord then
        error({ Message = "Sierra item record cannot be nil or false" })

    end


    local itemRecordId = itemRecord.id or ""


    for i_vf, v_varField in ipairs(itemRecord.varFields or {}) do
        if v_varField and v_varField.fieldTag == varField then

            if not IsNilOrBlank(subField) then

                for i_sf, v_subField in ipairs(v_varField.subFields or {}) do

                    if v_subField and v_subField.tag == subField then

                        if v_subField.content then
                            local content = v_subField.content
                            SierraApi.Log:DebugFormat(
                                "Sierra item record \"{0}\" varField \"{1}\" subField \"{2}\" contains \"{3}\".",
                                itemRecordId, varField, subField, content)
                            return content
                        else
                            SierraApi.Log:WarnFormat(
                                "Sierra item record \"{0}\" varField \"{1}\" subField \"{2}\" has no \"content\" property.", 
                                itemRecordId, varField, subField)
                            return nil
                        end
                    end
                end

                SierraApi.Log:WarnFormat(
                    "Sierra item record \"{0}\" varField \"{1}\" has no subFields with tag \"{2}\".",
                    itemRecordId, varField, subField)
                return nil
            end

            if v_varField.content then
                local content = v_varField.content
                SierraApi.Log:DebugFormat(
                    "Sierra item record \"{0}\" varField \"{1}\" contains \"{2}\".",
                    itemRecordId, varField, content)
                return content
            else
                SierraApi.Log:WarnFormat(
                    "Sierra item record \"{0}\" varField \"{1}\" has no \"content\" property.", 
                    itemRecordId, varField)
                return nil
            end
        end
    end

    SierraApi.Log:DebugFormat(
        "Sierra item record \"{0}\" does not contain varField \"{1}\"", 
        itemRecordId, varField)
    return nil
end


function SierraApi:GetVarFieldMarcData (itemRecord, varField)
    --[[
        Gets the marcTag, ind1, and ind2 values from
        a varField, if available. Returns the results
        as a table:

        {
            marcTag = "100",
            ind1 = "1",
            ind2 = " "
        }

        If a value is not available, the output table
        will store nil as the value, which will cause
        the key to not be present in the output.

        If the varField cannot be found, nil will be
        returned instead of a table.
    ]]

    if not type(varField) == "string" then
        error({ Message = "varField argument must be a string" })

    elseif not itemRecord then
        error({ Message = "Item record cannot be nil or false." })

    elseif not itemRecord.varFields then
        error({ Message = "Item record does not contain varFields" })

    end


    local itemRecordId = itemRecord.id or ""

    for i_vf, v_varField in ipairs(itemRecord.varFields or {}) do
        if v_varField and v_varField.fieldTag == varField then

            SierraApi.Log:DebugFormat(
                "Found varField \"{0}\" for item record \"{1}\". Returning its MARC data.",
                varField, itemRecordId)

            return {
                marcTag = v_varField.marcTag,
                ind1 = v_varField.ind1,
                ind2 = v_varField.ind2
            }
        end
    end

    SierraApi.Log:DebugFormat(
        "Could not find varField \"{0}\" under item record \"{1}\".",
        varField, itemRecordId)

    return nil
end


function SierraApi:GetFixedField (itemRecord, fixedField)
    --[[
        Gets a particular fixedField from a particular item
        record. Returns nil if no matching fixedField is
        found for the specified fixedField identifier.

        Fixed fields contain a few properties, so the
        output will be returned as a table. Below is
        an example of the output data format. The
        display property is not always available.

        {
            label = "LANG",
            value = "eng",
            display = "English"
        }
    ]]

    if not type(fixedField) == "string" then 
        error({ Message = "fixedField argument must be a string" })

    elseif not itemRecord then
        error({ Message = "Item record argument must be initialized" })

    elseif not itemRecord.fixedFields then
        error({ Message = "Item record does not contain fixedFields" })

    end


    if not itemRecord.fixedFields[fixedField] then
        SierraApi.Log:WarnFormat(
            "Item Record \"{0}\" does not contain fixedField \"{1}\"",
            itemRecord.id,
            fixedField)
        return nil
    end

    return itemRecord.fixedFields[fixedField]
end


function SierraApi:BuildItemsWebClient ()
    --[[
        Builds a WebClient that has headers which are needed
        for the items and bibs APIs of the Sierra API.
    ]]

    if not (type(self.AccessToken) == "string") or self.AccessToken == "" then
        error({ Message = "Cannot create Sierra API Web Client. Access token is blank." })
    end

    local webClient = SierraApi.Types["WebClient"]()
    webClient.Headers:Clear()
    webClient.Headers:Add("Authorization", "Bearer " .. self.AccessToken)

    if not IsNilOrBlank(self.UserAgent) then
        webClient.Headers:Add("User-Agent", self.UserAgent)
    end

    return webClient
end


function SierraApi:HandleUploadError(returnedError)
	local message = "";

	if returnedError and returnedError.Message then
		message = returnedError.Message;
		if (returnedError.InnerException) then
			message = message .. "\r\n" .. self:HandleUploadError(returnedError.InnerException);

			if returnedError.InnerException.Response and returnedError.InnerException.Response ~= "Response" then
				-- This is necessary to get the response body from exceptions thrown by WebClients.
				local streamReader = SierraApi.Types["StreamReader"](returnedError.InnerException.Response:GetResponseStream());
				local responseContent = streamReader:ReadToEnd();
                local response = JsonParser:ParseJSON(tostring(responseContent));

				message = message .. "\r\nDetails: " .. (response["httpStatus"] or "") .. " - " .. (response["code"] or "") .. " - " .. (response["name"] or "") .. " - " .. (response["description"] or "");
			end
		end
	elseif returnedError then
		message = returnedError;
	end

    return message;
end

function SierraApi:Base64Encode (plainText)
    --[[
        Encodes the input text in base64.
    ]]

    if not type(plainText) == "string" then
        error({ Message = "plainText argument must be a string." });
    end

    -- Due to the NLua Byte array bug, this code doesn't work in Aeon 5.2. We do the conversion in a .NET assembly instead.
    -- local textUTF8 = SierraApi.Types["Encoding"].UTF8:GetBytes(plainText)
    -- local textBase64 = SierraApi.Types["Convert"].ToBase64String(textUTF8)

    -- Arguments passed to Invoke must be in an object array.
    local objectArray = SierraApi.Types["System.Array"].CreateInstance(SierraApi.Types["System.Type"].GetType("System.Object"), 1);
	objectArray[0] = plainText;

    --[[
        StringToBase64 is the following C# method:

            public static string StringToBase64(string input)
            {
                byte[] bytes = Encoding.UTF8.GetBytes(input);
                return Convert.ToBase64String(bytes);
            }
    ]]
	local textBase64 = Base64Converter:GetMethod("StringToBase64"):Invoke(nil, objectArray);

    return textBase64;
end


function SierraApi:IsType (o, t)
    --[[
        Determines if the specified object "o" is of 
        .NET type "t". t should be a string of the full 
        name of the .NET type, such as "System.DateTime"
    ]] 

    if ((o and type(o) == "userdata") and (t and type(t) == "string")) then
        local comparisonType = SierraApi.Types["System.Type"].GetType(t)

        SierraApi.Log:Debug(o:GetType().FullName)

        if (comparisonType) then
            -- The comparison type was successfully loaded so we can do a check
            -- that the object can be assigned to the comparison type.
            return comparisonType:IsAssignableFrom(o:GetType()), true
        else
            -- The comparison type was could not be loaded so we can only check
            -- based on the names of the types.
            return (o:GetType().FullName == t), false
        end
    end

    return false, false
end

-- =========================================================
-- Load settings and .NET Assemblies
-- =========================================================


local Settings = {}
Settings.RequestMonitorQueue = GetSetting("RequestMonitorQueue")
Settings.SuccessRouteQueue = GetSetting("SuccessRouteQueue")
Settings.ErrorRouteQueue = GetSetting("ErrorRouteQueue")

Settings.SierraApiUrl = GetSetting("SierraApiUrl")
Settings.ClientKey = GetSetting("ClientKey")
Settings.ClientSecret = GetSetting("ClientSecret")
Settings.UserAgent = GetSetting("UserAgent")

Settings.BibIdSourceField = GetSetting("BibIdSourceField")
Settings.VolumeSourceField = GetSetting("VolumeSourceField")
Settings.CleanUpVolumeSourceField = GetSetting("CleanUpVolumeSourceField")

Settings.VolumeDestinationField = GetSetting("VolumeDestinationField")
Settings.BarcodeDestinationField = GetSetting("BarcodeDestinationField")

Settings.VolumeSourceFieldRegularExpression = GetSetting("VolumeSourceFieldRegularExpression")
Settings.ExactSearch = GetSetting("ExactSearch")
Settings.ReplaceVolumeWhenNotNull = GetSetting("ReplaceVolumeWhenNotNull")

Settings.LocationDestinationField = GetSetting("LocationDestinationField")
Settings.LocationValueType = GetSetting("LocationValueType")


luanet.load_assembly("System")
luanet.load_assembly("log4net")
luanet.load_assembly("Mscorlib")


local Types = {}
Types["System.Type"] = luanet.import_type("System.Type")
Types["WebClient"] = luanet.import_type("System.Net.WebClient")
Types["StreamReader"] = luanet.import_type("System.IO.StreamReader")
Types["NameValueCollection"] = luanet.import_type("System.Collections.Specialized.NameValueCollection")
Types["Encoding"] = luanet.import_type("System.Text.Encoding")
Types["LogManager"] = luanet.import_type("log4net.LogManager")
Types["Regex"] = luanet.import_type("System.Text.RegularExpressions.Regex")


-- =========================================================
-- Main
-- =========================================================


local isCurrentlyProcessing = false
local sierraApi = nil


local Log = Types["LogManager"].GetLogger(JsonParser.rootLogger)


function Init ()
    RegisterSystemEventHandler("SystemTimerElapsed", "TimerElapsed")
end


function TimerElapsed (eventArgs)
    --[[
        Function that is called whenever the
        system manager triggers server addon
        execution.
    ]]

    if (not isCurrentlyProcessing) then
        isCurrentlyProcessing = true

        Log:Debug("Addon Settings: ")
        for settingKey, settingValue in pairs(Settings) do
            if settingKey == "ClientKey" or settingKey == "ClientSecret" then
                Log:DebugFormat("{0}: [REDACTED]", settingKey)
            else
                Log:DebugFormat("{0}: {1}", settingKey, settingValue)
            end
        end

        local successfulAddonExecution, error = pcall(function()
            local successfulAddonExecution, error = pcall(function()
                if not sierraApi then
                    sierraApi = SierraApi:Create(Settings.SierraApiUrl)
                end

                local accessToken = sierraApi:UpdateAccessToken(Settings.ClientKey, Settings.ClientSecret)
                Log:Debug("Generated Access Token: [REDACTED]")

                ProcessDataContexts("TransactionStatus", Settings.RequestMonitorQueue, "HandleRequests")
            end)

            if not successfulAddonExecution then
                SierraApi:HandleUploadError(error)
            end
        end)

        if not successfulAddonExecution then
            Log:Error("Unsuccessful addon execution.")
            Log:Error(error.Message or error)
        end

        isCurrentlyProcessing = false
    else
        Log:Debug("Addon is still executing.")
    end
end


-- =========================================================
-- ProcessDataContext functionality
-- =========================================================


function HandleRequests ()
    --[[
        Must be called from a ProcessDataContexts function.
        Runs for every transaction that meets the criteria specified
        by the ProcessDataContexts function.
    ]]

    local tn = GetFieldValue("Transaction", "TransactionNumber")
    Log:DebugFormat("Found transaction number {0} in \"{1}\"", tn, Settings.RequestMonitorQueue)

    local regex
    if not IsNilOrBlank(Settings.VolumeSourceFieldRegularExpression) then
        regex = Types["Regex"](Settings.VolumeSourceFieldRegularExpression)
        Log:DebugFormat("Found Regex \"{0}\" for VolumeSourceField.", Settings.VolumeSourceFieldRegularExpression)
    else
        Log:Debug("No Regex found.")
    end

    local success, result = pcall(
        function()
            local fieldFetchSuccess, bibIdCandidates, transactionVolume = pcall(
                function()
                    Log:DebugFormat("Getting BibID from transaction.{0}", Settings.BibIdSourceField)
                    local bibIdCandidates = GetBibIdCandidates(GetFieldValue("Transaction", Settings.BibIdSourceField))
                    local transactionVolume = GetFieldValue("Transaction", Settings.VolumeSourceField);
                    if regex ~= nil and not IsNilOrBlank(transactionVolume) then
                        local match = regex:Match(transactionVolume);
                            if match.Success and match.Value ~= "" then
                                Log:DebugFormat("Using Regex for volume source field {0} results in match \"{1}\"", Settings.VolumeSourceField, match.Value);
                                transactionVolume = match.Value;
                            end
                    else
                        Log:DebugFormat("Getting volume source field {0}", Settings.VolumeSourceField)
                        transactionVolume = transactionVolume;
                    end
                    return bibIdCandidates, transactionVolume
                end
            )

            if not(fieldFetchSuccess) then
                Log:ErrorFormat("Error fetching BibID and Volume fields from Transaction {0}.", tn)
                error({ Message = "Error fetching BibID and Volume fields from the Transactions table." })
            end

            Log:DebugFormat("Volume: {0}", transactionVolume)

            local sierraRecords = {}
            for i_candidate, bibIdCandidate in ipairs(bibIdCandidates) do
                Log:InfoFormat("Transaction {0}: searching Sierra with BibID {1}", tn, bibIdCandidate)
                local itemCount
                -- Two matches are enough to know the result is "too many".
                sierraRecords, itemCount = sierraApi:GetItems(bibIdCandidate, transactionVolume, Settings.ExactSearch, 2)

                -- Try the next candidate only if Sierra has no bib with this number.
                -- If this bib is real, a match on a different bib would be wrong.
                if itemCount > 0 then
                    break
                end

                if bibIdCandidates[i_candidate + 1] and sierraApi:BibExists(bibIdCandidate) then
                    Log:InfoFormat("Transaction {0}: bib {1} exists in Sierra but has no items. The addon will not try BibID {2}.",
                        tn, bibIdCandidate, bibIdCandidates[i_candidate + 1])
                    break
                end
            end

            if #sierraRecords <= 0 then
                error({ Message = "No Sierra records were returned for the specified bibId and volume" })
            elseif #sierraRecords > 1 then
                error({ Message = "Too many Sierra records were returned for the specified bibId and volume" })
            end


            local _, sierraRecord = next(sierraRecords, nil)
            local sierraRecordVolume = SierraApi:GetVarFieldValue(sierraRecord, "v")

            if Settings.CleanUpVolumeSourceField then
                local volStartIndex, volEndIndex = FindVolume(transactionVolume, sierraRecordVolume)

                local nextTransactionVol = 
                    transactionVolume:sub(1, volStartIndex - 1) ..
                    transactionVolume:sub(volEndIndex + 1)

                Log:DebugFormat(
                    "Cleaning up VolumeSourceField. (Before: \"{0}\") (After: \"{1}\")",
                    transactionVolume,
                    nextTransactionVol)

                SetFieldValue("Transaction", Settings.VolumeSourceField, nextTransactionVol);
                SaveDataSource("Transaction")
            end

            if not IsNilOrBlank(Settings.VolumeDestinationField) then
                local currentVolumeDestinationField = GetFieldValue("Transaction", Settings.VolumeDestinationField)
                if (Settings.ReplaceVolumeWhenNotNull or (not currentVolumeDestinationField) or currentVolumeDestinationField == "") then
                    Log:Debug("Populating volume destination field")
                    SetFieldValue("Transaction", Settings.VolumeDestinationField, sierraRecordVolume)
                    SaveDataSource("Transaction")
                end
            end

            if not IsNilOrBlank(Settings.BarcodeDestinationField) then
                Log:Debug("Populating barcode destination field")

                if (not type(sierraRecord.barcode) == "string") or sierraRecord.barcode == "" then
                    error({ Message = "Cannot populate barcode from Sierra. Barcode is either missing or blank." })
                end

                SetFieldValue("Transaction", Settings.BarcodeDestinationField, sierraRecord.barcode)
                SaveDataSource("Transaction")
            end

            if not IsNilOrBlank(Settings.LocationDestinationField) then
                Log:Debug("Populating location destination field")

                local locationValue
                if sierraRecord.location then
                    if Settings.LocationValueType == "code" then
                        locationValue = sierraRecord.location.code
                    else
                        locationValue = sierraRecord.location.name
                    end
                end

                if not IsNilOrBlank(locationValue) then
                    SetFieldValue("Transaction", Settings.LocationDestinationField, locationValue)
                    SaveDataSource("Transaction")
                else
                    Log:WarnFormat("Sierra item record does not contain location.{0}; leaving {1} unchanged.",
                        Settings.LocationValueType, Settings.LocationDestinationField)
                end
            end

            return nil
        end
    )

    if success then
        Log:InfoFormat("Addon successfully populated Transaction {0} with data from Sierra", tn)
        ExecuteCommand("Route", { tn, Settings.SuccessRouteQueue })

    else
        Log:ErrorFormat("Failed to populate transaction {0} with data from Sierra. Routing transaction to \"{1}\".", tn, Settings.ErrorRouteQueue)
        Log:Error(result.Message or result)
        ExecuteCommand("AddNote", { tn, result.Message or result })
        ExecuteCommand("Route", { tn, Settings.ErrorRouteQueue })

    end
end

function IsNilOrBlank(value)
	if not value or value == "" then
		return true;
	else
		return false;
	end
end

function FindVolume(transactionVolume, itemVolume)
    --[[
        Returns the start and end positions of the Sierra item's
        volume inside the transaction's volume, ignoring
        capitalization. Returns nil if it is not found.
    ]]

    return transactionVolume:lower():find(itemVolume:lower(), 1, true)
end

function GetSierraCheckDigit(recordDigits)
    --[[
        Calculates Sierra's check digit for a record number.
        Weights start at 2 on the rightmost digit and go up by 1
        to the left. The check digit is the weighted sum modulo 11,
        and a remainder of 10 is written as "x".
    ]]

    local sum = 0
    local weight = 2
    for i = #recordDigits, 1, -1 do
        sum = sum + tonumber(recordDigits:sub(i, i)) * weight
        weight = weight + 1
    end

    local remainder = sum % 11
    if remainder == 10 then
        return "x"
    end
    return tostring(remainder)
end

function GetBibIdCandidates(rawBibId)
    --[[
        Returns the record numbers to search Sierra with, in order.
        Sierra's API needs the record number without the "b" and
        without the check digit.

        If the value ends in a valid check digit, the first candidate
        keeps every digit and the second drops the last one.
        HandleRequests tries the second only if the first is not
        a real bib.
    ]]

    local value = Utility.Trim(rawBibId):lower()
    local digits = (value:gsub("%D", ""))

    if value:sub(-1) == "x" then
        -- Record numbers have no letters, so an "x" is always a check digit.
        Log:DebugFormat("BibID \"{0}\" ends in check digit \"x\". Using {1}.", rawBibId, digits)
        return { digits }
    end

    if #digits >= 2 then
        local recordDigits = digits:sub(1, -2)
        if GetSierraCheckDigit(recordDigits) == digits:sub(-1) then
            Log:DebugFormat("BibID \"{0}\" may end in a check digit. Trying {1}, then {2}.", rawBibId, digits, recordDigits)
            return { digits, recordDigits }
        end
    end

    Log:DebugFormat("BibID \"{0}\" has no check digit. Using {1}.", rawBibId, digits)
    return { digits }
end

function TraverseError(err)
    if not err.GetType then
        -- Not a .NET type
        return nil;
    else
        if not err.Message then
            -- Not a .NET exception
            Log:Info(tostring(err));
            return nil;
        end
    end

    Log:Debug(err.Message);

    if err.InnerException then
        return TraverseError(err.InnerException);
    else
        return err.Message;
    end
end

function OnError(err)
    TraverseError(err);
end