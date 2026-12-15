-- AUTO-GENERATED bundle.lua -- jangan edit manual
local FILES = {}
FILES["prometheus.tokenizer"] = [==[-- This Script is Part of the Prometheus Obfuscator by levno-710
--
-- tokenizer.lua
-- Overview:
-- This Script provides a class for lexical Analysis of lua code.
-- This Tokenizer is Capable of tokenizing LuaU and Lua5.1
local Enums = require("prometheus.enums");
local util = require("prometheus.util");
local logger = require("logger");
local config = require("config");

local LuaVersion = Enums.LuaVersion;
local lookupify = util.lookupify;
local unlookupify = util.unlookupify;
local escape = util.escape;
local chararray = util.chararray;
local keys = util.keys;
local Tokenizer = {};

Tokenizer.EOF_CHAR = "<EOF>";
Tokenizer.WHITESPACE_CHARS = lookupify{
	" ", "\t", "\n", "\r",
}

Tokenizer.ANNOTATION_CHARS = lookupify(chararray("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_"))
Tokenizer.ANNOTATION_START_CHARS = lookupify(chararray("!@"))

Tokenizer.Conventions = Enums.Conventions;

Tokenizer.TokenKind = {
	Eof = "Eof",
	Keyword = "Keyword",
	Symbol = "Symbol",
	Ident = "Identifier",
	Number = "Number",
	String = "String",
}

Tokenizer.EOF_TOKEN = {
	kind = Tokenizer.TokenKind.Eof,
	value = "<EOF>",
	startPos = -1,
	endPos = -1,
	source = "<EOF>",
}

local function token(self, startPos, kind, value)
	local line, linePos = self:getPosition(self.index);
	local annotations = self.annotations
	self.annotations = {};
	return {
		kind = kind,
		value = value,
		startPos = startPos,
		endPos = self.index,
		source = self.source:sub(startPos + 1, self.index),
		line = line,
		linePos = linePos,
		annotations = annotations,
	}
end

local function generateError(self, message)
	local line, linePos = self:getPosition(self.index);
	return "Lexing Error at Position " .. tostring(line) .. ":" .. tostring(linePos) .. ", " .. message;
end

local function generateWarning(token, message)
	return "Warning at Position " .. tostring(token.line) .. ":" .. tostring(token.linePos) .. ", " .. message;
end

function Tokenizer:getPosition(i)
	local column = self.columnMap[i]

	if not column then --// `i` is bigger than self.length, this shouldn't happen, but it did. (Theres probably some error in the tokenizer, cant find it.)
		column = self.columnMap[#self.columnMap]
	end

	return column.id, column.charMap[i]
end

--// Prepare columnMap for getPosition
function Tokenizer:prepareGetPosition()
	local columnMap, column = {}, { charMap = {}, id = 1, length = 0 }

	for index = 1, self.length do
		local character = string.sub(self.source, index, index) -- NOTE_1: this could use table.clone to reduce amount of NEWTABLE (if that causes any performance issues)

		local columnLength = column.length + 1
		column.length = columnLength
		column.charMap[index] = columnLength

		if character == "\n" then
			column = { charMap = {}, id = column.id + 1, length = 0 } -- NOTE_1
		end

		columnMap[index] = column
	end

	self.columnMap = columnMap
end

-- Constructor for Tokenizer
function Tokenizer:new(settings)
	local luaVersion = (settings and (settings.luaVersion or settings.LuaVersion)) or LuaVersion.LuaU;
	local conventions = Tokenizer.Conventions[luaVersion];

	if(conventions == nil) then
		logger:error("The Lua Version \"" .. luaVersion .. "\" is not recognized by the Tokenizer! Please use one of the following: \"" .. table.concat(keys(Tokenizer.Conventions), "\",\"") .. "\"");
	end

	local tokenizer = {
		index = 0, -- Index where the current char is read
		length = 0,
		source = "", -- Source to Tokenize
		luaVersion = luaVersion, -- LuaVersion to be used while Tokenizing
		conventions = conventions;

		NumberChars = conventions.NumberChars,
		NumberCharsLookup = lookupify(conventions.NumberChars),
		Keywords = conventions.Keywords,
		KeywordsLookup = lookupify(conventions.Keywords),
		BinaryNumberChars = conventions.BinaryNumberChars,
		BinaryNumberCharsLookup = lookupify(conventions.BinaryNumberChars);
		BinaryNums = conventions.BinaryNums,
		HexadecimalNums = conventions.HexadecimalNums,
		HexNumberChars = conventions.HexNumberChars,
		HexNumberCharsLookup = lookupify(conventions.HexNumberChars),
		DecimalExponent = conventions.DecimalExponent,
		DecimalSeperators = conventions.DecimalSeperators,
		IdentChars = conventions.IdentChars,
		IdentCharsLookup = lookupify(conventions.IdentChars),

		EscapeSequences = conventions.EscapeSequences,
		NumericalEscapes = conventions.NumericalEscapes,
		EscapeZIgnoreNextWhitespace = conventions.EscapeZIgnoreNextWhitespace,
		HexEscapes = conventions.HexEscapes,
		UnicodeEscapes = conventions.UnicodeEscapes,

		SymbolChars = conventions.SymbolChars,
		SymbolCharsLookup = lookupify(conventions.SymbolChars),
		MaxSymbolLength = conventions.MaxSymbolLength,
		Symbols = conventions.Symbols,
		SymbolsLookup = lookupify(conventions.Symbols),

		StringStartLookup = lookupify({"\"", "\'"}),
		annotations = {},
	};

	setmetatable(tokenizer, self);
	self.__index = self;

	return tokenizer;
end

-- Reset State of Tokenizer to Tokenize another File
function Tokenizer:reset()
	self.index = 0;
	self.length = 0;
	self.source = "";
	self.annotations = {};
	self.columnMap = {};
end

-- Append String to this Tokenizer
function Tokenizer:append(code)
	self.source = self.source .. code
	self.length = self.length + code:len();
	self:prepareGetPosition();
end

-- Function to peek the n'th char in the source of the tokenizer
local function peek(self, n)
	n = n or 0;
	local i = self.index + n + 1;
	if i > self.length then
		return Tokenizer.EOF_CHAR
	end
	return self.source:sub(i, i);
end

-- Function to get the next char in the source
local function get(self)
	local i = self.index + 1;
	if i > self.length then
		logger:error(generateError(self, "Unexpected end of Input"));
	end
	self.index = self.index + 1;
	return self.source:sub(i, i);
end

-- The same as get except it throws an Error if the char is not contained in charOrLookup
local function expect(self, charOrLookup)
	if(type(charOrLookup) == "string") then
		charOrLookup = {[charOrLookup] = true};
	end

	local char = peek(self);
	if charOrLookup[char] ~= true then
		local etb = unlookupify(charOrLookup);
		for i, v in ipairs(etb) do
			etb[i] = escape(v);
		end
		local errorMessage = "Unexpected char \"" .. escape(char) .. "\"! Expected one of \"" .. table.concat(etb, "\",\"") .. "\"";
		logger:error(generateError(self, errorMessage));
	end

	self.index = self.index + 1;
	return char;
end

-- Returns wether the n'th char is in the lookup
local function is(self, charOrLookup, n)
	local char = peek(self, n);
	if(type(charOrLookup) == "string") then
		return char == charOrLookup;
	end
	return charOrLookup[char];
end

function Tokenizer:parseAnnotation()
	if is(self, Tokenizer.ANNOTATION_START_CHARS) then
		self.index = self.index + 1;
		local source, length = {}, 0;
		while(is(self, Tokenizer.ANNOTATION_CHARS)) do
			source[length + 1] = get(self)
			length = #source
		end
		if length > 0 then
			self.annotations[string.lower(table.concat(source))] = true;
		end
		return nil;
	end
	return get(self);
end

-- skip one or 0 Comments and return wether one was found
function Tokenizer:skipComment()
	if(is(self, "-", 0) and is(self, "-", 1)) then
		self.index = self.index + 2;
		if(is(self, "[")) then
			self.index = self.index + 1;
			local eqCount = 0;
			while(is(self, "=")) do
				self.index = self.index + 1;
				eqCount = eqCount + 1;
			end
			if(is(self, "[")) then
				-- Multiline Comment
				-- Get all Chars to Closing bracket but also consider that the count of equal signs must be the same
				while true do
					if(self:parseAnnotation() == ']') then
						local eqCount2 = 0;
						while(is(self, "=")) do
							self.index = self.index + 1;
							eqCount2 = eqCount2 + 1;
						end
						if(is(self, "]")) then
							if(eqCount2 == eqCount) then
								self.index = self.index + 1;
								return true
							end
						end
					end
				end
			end
		end
		-- Single Line Comment
		-- Get all Chars to next Newline
		while(self.index < self.length and self:parseAnnotation() ~= "\n") do end
		return true;
	end
	return false;
end

-- skip All Whitespace and Comments to next Token
function Tokenizer:skipWhitespaceAndComments()
	while self:skipComment() do end
	while is(self, Tokenizer.WHITESPACE_CHARS) do
		self.index = self.index + 1;
		while self:skipComment() do end
	end
end

local function int(self, chars, seperators)
	local buffer = {};
	while true do
		if (is(self, chars)) then
			buffer[#buffer + 1] = get(self)
		elseif (is(self, seperators)) then
			self.index = self.index + 1;
		else
			break
		end
	end
	return table.concat(buffer);
end

-- Lex the next token as a Number
function Tokenizer:number()
	local startPos = self.index;
	local source = expect(self, setmetatable({["."] = true}, {__index = self.NumberCharsLookup}));

	if source == "0" then
		if self.BinaryNums and is(self, lookupify(self.BinaryNums)) then
			self.index = self.index + 1;
			source = int(self, self.BinaryNumberCharsLookup, lookupify(self.DecimalSeperators or {}));
			local value = tonumber(source, 2);
			return token(self, startPos, Tokenizer.TokenKind.Number, value);
		end

		if self.HexadecimalNums and is(self, lookupify(self.HexadecimalNums)) then
			self.index = self.index + 1;
			source = int(self, self.HexNumberCharsLookup, lookupify(self.DecimalSeperators or {}));
			local value = tonumber(source, 16);
			return token(self, startPos, Tokenizer.TokenKind.Number, value);
		end
	end

	if source == "." then
		source = source .. int(self, self.NumberCharsLookup, lookupify(self.DecimalSeperators or {}));
	else
		source = source .. int(self, self.NumberCharsLookup, lookupify(self.DecimalSeperators or {}));
		if(is(self, ".")) then
			source = source .. get(self) .. int(self, self.NumberCharsLookup, lookupify(self.DecimalSeperators or {}));
		end
	end

	if(self.DecimalExponent and is(self, lookupify(self.DecimalExponent))) then
		source = source .. get(self);
		if(is(self, lookupify({"+","-"}))) then
			source = source .. get(self);
		end
		local v = int(self, self.NumberCharsLookup, lookupify(self.DecimalSeperators or {}));
		if(v:len() < 1) then
			logger:error(generateError(self, "Expected a Valid Exponent!"));
		end
		source = source .. v;
	end

	local value = tonumber(source);
	return token(self, startPos, Tokenizer.TokenKind.Number, value);
end

-- Lex the Next Token as Identifier or Keyword
function Tokenizer:ident()
	local startPos = self.index;
	local source = expect(self, self.IdentCharsLookup)
	local sourceAddContent = {source}
	while(is(self, self.IdentCharsLookup)) do
		-- source = source .. get(self);
		table.insert(sourceAddContent, get(self))
	end
	source = table.concat(sourceAddContent)
	if(self.KeywordsLookup[source]) then
		return token(self, startPos, Tokenizer.TokenKind.Keyword, source);
	end

	local tk = token(self, startPos, Tokenizer.TokenKind.Ident, source);

	if(string.sub(source, 1, string.len(config.IdentPrefix)) == config.IdentPrefix) then
		logger:warn(generateWarning(tk, string.format("identifiers should not start with \"%s\" as this may break the program", config.IdentPrefix)));
	end

	return tk;
end

function Tokenizer:singleLineString()
	local startPos = self.index;
	local startChar = expect(self, self.StringStartLookup);
	local buffer = {};

	while (not is(self, startChar)) do
		local char = get(self);

		-- Single Line String may not contain Linebreaks except when they are escaped by \
		if(char == '\n') then
			self.index = self.index - 1;
			logger:error(generateError(self, "Unterminated String"));
		end


		if(char == "\\") then
			char = get(self);

			local escape = self.EscapeSequences[char];
			if(type(escape) == "string") then
				char = escape;

			elseif(self.NumericalEscapes and self.NumberCharsLookup[char]) then
				local numstr = char;

				if(is(self, self.NumberCharsLookup)) then
					char = get(self);
					numstr = numstr .. char;
				end

				if(is(self, self.NumberCharsLookup)) then
					char = get(self);
					numstr = numstr .. char;
				end

				char = string.char(tonumber(numstr));

			elseif(self.UnicodeEscapes and char == "u") then
				expect(self, "{");
				local num = "";
				while (is(self, self.HexNumberCharsLookup)) do
					num = num .. get(self);
				end
				expect(self, "}");
				char = util.utf8char(tonumber(num, 16));
			elseif(self.HexEscapes and char == "x") then
				local hex = expect(self, self.HexNumberCharsLookup) .. expect(self, self.HexNumberCharsLookup);
				char = string.char(tonumber(hex, 16));
			elseif(self.EscapeZIgnoreNextWhitespace and char == "z") then
				char = "";
				while(is(self, Tokenizer.WHITESPACE_CHARS)) do
					self.index = self.index + 1;
				end
			end
		end

		--// since table.insert is slower in lua51
		buffer[#buffer + 1] = char
	end

	expect(self, startChar);

	return token(self, startPos, Tokenizer.TokenKind.String, table.concat(buffer))
end

function Tokenizer:multiLineString()
	local startPos = self.index;
	if(is(self, "[")) then
		self.index = self.index + 1;
		local eqCount = 0;
		while(is(self, "=")) do
			self.index = self.index + 1;
			eqCount = eqCount + 1;
		end
		if(is(self, "[")) then
			-- Multiline String
			-- Parse String to Closing bracket but also consider that the count of equal signs must be the same

			-- Skip Leading newline if existing
			self.index = self.index + 1;
			if(is(self, "\n")) then
				self.index = self.index + 1;
			end

			local value = "";
			while true do
				local char = get(self);
				if(char == ']') then
					local eqCount2 = 0;
					while(is(self, "=")) do
						char = char .. get(self);
						eqCount2 = eqCount2 + 1;
					end
					if(is(self, "]")) then
						if(eqCount2 == eqCount) then
							self.index = self.index + 1;
							return token(self, startPos, Tokenizer.TokenKind.String, value), true
						end
					end
				end
				value = value .. char;
			end
		end
	end
	self.index = startPos;
	return nil, false -- There was not an actual multiline string at the given Position
end

function Tokenizer:symbol()
	local startPos = self.index;
	for len = self.MaxSymbolLength, 1, -1 do
		local str = self.source:sub(self.index + 1, self.index + len);
		if self.SymbolsLookup[str] then
			self.index = self.index + len;
			return token(self, startPos, Tokenizer.TokenKind.Symbol, str);
		end
	end
	logger:error(generateError(self, "Unknown Symbol"));
end


-- get the Next token
function Tokenizer:next()
	-- Skip All Whitespace before the token
	self:skipWhitespaceAndComments();

	local startPos = self.index;
	if startPos >= self.length then
		return token(self, startPos, Tokenizer.TokenKind.Eof);
	end

	-- Numbers
	if(is(self, self.NumberCharsLookup)) then
		return self:number();
	end

	-- Identifiers and Keywords
	if(is(self, self.IdentCharsLookup)) then
		return self:ident();
	end

	-- Singleline String Literals
	if(is(self, self.StringStartLookup)) then
		return self:singleLineString();
	end

	-- Multiline String Literals
	if(is(self, "[", 0)) then
		-- The isString variable is due to the fact that "[" could also be a symbol for indexing
		local value, isString = self:multiLineString();
		if isString then
			return value;
		end
	end

	-- Number starting with dot
	if(is(self, ".") and is(self, self.NumberCharsLookup, 1)) then
		return self:number();
	end

	-- Symbols
	if(is(self, self.SymbolCharsLookup)) then
		return self:symbol();
	end


	logger:error(generateError(self, "Unexpected char \"" .. escape(peek(self)) .. "\"!"));
end

function Tokenizer:scanAll()
	local tb = {};
	repeat
		local token = self:next();
		table.insert(tb, token);
	until token.kind == Tokenizer.TokenKind.Eof
	return tb
end

return Tokenizer
]==]
FILES["prometheus.enums"] = [==[-- This Script is Part of the Prometheus Obfuscator by levno-710
--
-- enums.lua
--
-- This Script provides some enums used by the Obfuscator.

local Enums = {};

local chararray = require("prometheus.util").chararray;

Enums.LuaVersion = {
	LuaU = "LuaU" ,
	Lua51 = "Lua51",
}

Enums.Conventions = {
	[Enums.LuaVersion.Lua51] = {
		Keywords = {
			"and", "break", "do", "else", "elseif",
			"end", "false", "for", "function", "if",
			"in", "local", "nil", "not", "or",
			"repeat", "return", "then", "true", "until", "while"
		},

		SymbolChars = chararray("+-*/%^#=~<>(){}[];:,."),
		MaxSymbolLength = 3,
		Symbols = {
			"+", "-", "*", "/", "%", "^", "#",
			"==", "~=", "<=", ">=", "<", ">", "=",
			"(", ")", "{", "}", "[", "]",
			";", ":", ",", ".", "..", "...",
		},

		IdentChars = chararray("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_0123456789"),
		NumberChars = chararray("0123456789"),
		HexNumberChars = chararray("0123456789abcdefABCDEF"),
		BinaryNumberChars = {"0", "1"},
		DecimalExponent = {"e", "E"},
		HexadecimalNums = {"x", "X"},
		BinaryNums = {"b", "B"},
		DecimalSeperators = false,

		EscapeSequences = {
			["a"] = "\a";
			["b"] = "\b";
			["f"] = "\f";
			["n"] = "\n";
			["r"] = "\r";
			["t"] = "\t";
			["v"] = "\v";
			["\\"] = "\\";
			["\""] = "\"";
			["\'"] = "\'";
		},
		NumericalEscapes = true,
		EscapeZIgnoreNextWhitespace = true,
		HexEscapes = true,
		UnicodeEscapes = true,
	},
	[Enums.LuaVersion.LuaU] = {
		Keywords = {
			"and", "break", "do", "else", "elseif", "continue",
			"end", "false", "for", "function", "if",
			"in", "local", "nil", "not", "or",
			"repeat", "return", "then", "true", "until", "while"
		},

		SymbolChars = chararray("+-*/%^#=~<>(){}[];:,."),
		MaxSymbolLength = 3,
		Symbols = {
			"+", "-", "*", "/", "%", "^", "#",
			"==", "~=", "<=", ">=", "<", ">", "=",
			"+=", "-=", "/=", "%=", "^=", "..=", "*=",
			"(", ")", "{", "}", "[", "]",
			";", ":", ",", ".", "..", "...",
			"::", "->", "?", "|", "&",
		},

		IdentChars = chararray("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_0123456789"),
		NumberChars = chararray("0123456789"),
		HexNumberChars = chararray("0123456789abcdefABCDEF"),
		BinaryNumberChars = {"0", "1"},
		DecimalExponent = {"e", "E"},
		HexadecimalNums = {"x", "X"},
		BinaryNums = {"b", "B"},
		DecimalSeperators = {"_"},

		EscapeSequences = {
			["a"] = "\a";
			["b"] = "\b";
			["f"] = "\f";
			["n"] = "\n";
			["r"] = "\r";
			["t"] = "\t";
			["v"] = "\v";
			["\\"] = "\\";
			["\""] = "\"";
			["\'"] = "\'";
		},
		NumericalEscapes = true,
		EscapeZIgnoreNextWhitespace = true,
		HexEscapes = true,
		UnicodeEscapes = true,
	},
}

return Enums;
]==]
FILES["prometheus.parser"] = [==[-- This Script is Part of the Prometheus Obfuscator by levno-710
--
-- parser.lua
-- Overview:
-- This Script provides a class for parsing of lua code.
-- This Parser is Capable of parsing LuaU and Lua5.1
--
-- Note that when parsing LuaU "continue" is treated as a Keyword, so no variable may be named "continue" even though this would be valid in LuaU
--
-- Settings Object:
-- luaVersion : The LuaVersion of the Script - Currently Supported : Lua51 and LuaU
--

local Tokenizer = require("prometheus.tokenizer");
local Enums = require("prometheus.enums");
local util = require("prometheus.util");
local Ast = require("prometheus.ast");
local Scope = require("prometheus.scope");
local logger = require("logger");

local AstKind = Ast.AstKind;

local LuaVersion = Enums.LuaVersion;
local lookupify = util.lookupify;

local TokenKind = Tokenizer.TokenKind;

local Parser = {};

local ASSIGNMENT_NO_WARN_LOOKUP = lookupify{
	AstKind.NilExpression,
	AstKind.FunctionCallExpression,
	AstKind.PassSelfFunctionCallExpression,
	AstKind.VarargExpression
};

local CALLABLE_PREFIX_EXPRESSION_LOOKUP = lookupify{
	AstKind.VariableExpression,
	AstKind.IndexExpression,
	AstKind.FunctionCallExpression,
	AstKind.PassSelfFunctionCallExpression
};

local function generateError(self, message)
	local token;
	if(self.index > self.length) then
		token = self.tokens[self.length];
	elseif(self.index < 1) then
		return "Parsing Error at Position 0:0, " .. message;
	else
		token = self.tokens[self.index];
	end

	return "Parsing Error at Position " .. tostring(token.line) .. ":" .. tostring(token.linePos) .. ", " .. message;
end

local function generateWarning(token, message)
	return "Warning at Position " .. tostring(token.line) .. ":" .. tostring(token.linePos) .. ", " .. message;
end

function Parser:new(settings)
	local luaVersion = (settings and (settings.luaVersion or settings.LuaVersion)) or LuaVersion.LuaU;
	local parser = {
		luaVersion = luaVersion,
		tokenizer = Tokenizer:new({
			luaVersion = luaVersion
		}),
		tokens = {};
		length = 0;
		index = 0;
	};

	setmetatable(parser, self);
	self.__index = self;

	return parser;
end

-- Function to peek the n'th token
local function peek(self, n)
	n = n or 0;
	local i = self.index + n + 1;
	if i > self.length then
		return Tokenizer.EOF_TOKEN;
	end
	return self.tokens[i];
end

-- Function to get the next Token
local function get(self)
	local i = self.index + 1;
	if i > self.length then
		error(generateError(self, "Unexpected end of Input"));
	end
	self.index = self.index + 1;
	local tk = self.tokens[i];

	return tk;
end

local function is(self, kind, sourceOrN, n)
	local token = peek(self, n);

	local source = nil;
	if(type(sourceOrN) == "string") then
		source = sourceOrN;
	else
		n = sourceOrN;
	end
	n = n or 0;

	if(token.kind == kind) then
		if(source == nil or token.source == source) then
			return true;
		end
	end

	return false;
end

local function consume(self, kind, source)
	if(is(self, kind, source)) then
		self.index = self.index + 1;
		return true;
	end
	return false;
end

local function expect(self, kind, source)
	if(is(self, kind, source, 0)) then
		return get(self);
	end

	local token = peek(self);
	if self.disableLog then error() end
	if(source) then
		logger:error(generateError(self, string.format("unexpected token <%s> \"%s\", expected <%s> \"%s\"", token.kind, token.source, kind, source)));
	else
		logger:error(generateError(self, string.format("unexpected token <%s> \"%s\", expected <%s>", token.kind, token.source, kind)));
	end
end

-- Parse the given code to an Abstract Syntax Tree
function Parser:parse(code)
	self.tokenizer:append(code);
	self.tokens = self.tokenizer:scanAll();
	self.length = #self.tokens;

	-- Create Global Variable Scope
	local globalScope = Scope:newGlobal();

	local ast = Ast.TopNode(self:block(globalScope, false), globalScope);
	-- File Must be Over when Top Node is Fully Parsed
	expect(self, TokenKind.Eof);

	logger:debug("Cleaning up Parser for next Use ...")
	-- Clean Up
	self.tokenizer:reset();
	self.tokens = {};
	self.index = 0;
	self.length = 0;

	logger:debug("Cleanup Done")

	return ast;
end

-- Parse a Code Block
function Parser:block(parentScope, currentLoop, scope)
	scope = scope or Scope:new(parentScope);
	local statements = {};

	repeat
		local statement, isTerminatingStatement = self:statement(scope, currentLoop);
		table.insert(statements, statement);
	until isTerminatingStatement or not statement

	-- Consume Eventual Semicolon after terminating return, break or continue
	consume(self, TokenKind.Symbol, ";");

	return Ast.Block(statements, scope);
end

function Parser:statement(scope, currentLoop)
	-- Skip all semicolons before next real statement
	-- NOP statements are therefore ignored
	while(consume(self, TokenKind.Symbol, ";")) do

	end

	-- Break Statement - only valid inside of Loops
	if(consume(self, TokenKind.Keyword, "break")) then
		if(not currentLoop) then
			if self.disableLog then error() end;
			logger:error(generateError(self, "the break Statement is only valid inside of loops"));
		end
		-- Return true as Second value because break must be the last Statement in a block
		return Ast.BreakStatement(currentLoop, scope), true;
	end

	-- Continue Statement - only valid inside of Loops - only valid in LuaU
	if(self.luaVersion == LuaVersion.LuaU and consume(self, TokenKind.Keyword, "continue")) then
		if(not currentLoop) then
			if self.disableLog then error() end;
			logger:error(generateError(self, "the continue Statement is only valid inside of loops"));
		end
		-- Return true as Second value because continue must be the last Statement in a block
		return Ast.ContinueStatement(currentLoop, scope), true;
	end

	-- do ... end Statement
	if(consume(self, TokenKind.Keyword, "do")) then
		local body = self:block(scope, currentLoop);
		expect(self, TokenKind.Keyword, "end");
		return Ast.DoStatement(body);
	end

	-- While Statement
	if(consume(self, TokenKind.Keyword, "while")) then
		local condition = self:expression(scope);
		expect(self, TokenKind.Keyword, "do");
		local stat = Ast.WhileStatement(nil, condition, scope);
		stat.body = self:block(scope, stat);
		expect(self, TokenKind.Keyword, "end");
		return stat;
	end

	-- Repeat Statement
	if(consume(self, TokenKind.Keyword, "repeat")) then
		local repeatScope = Scope:new(scope);
		local stat = Ast.RepeatStatement(nil, nil, scope);
		stat.body = self:block(nil, stat, repeatScope);
		expect(self, TokenKind.Keyword, "until");
		stat.condition = self:expression(repeatScope);
		return stat;
	end

	-- Return Statement
	if(consume(self, TokenKind.Keyword, "return")) then
		local args = {};
		if(not is(self, TokenKind.Keyword, "end") and not is(self, TokenKind.Keyword, "elseif") and not is(self, TokenKind.Keyword, "else") and not is(self, TokenKind.Symbol, ";") and not is(self, TokenKind.Eof)) then
			args = self:exprList(scope);
		end
		-- Return true as Second value because return must be the last Statement in a block
		return Ast.ReturnStatement(args), true;
	end

	-- If Statement
	if(consume(self, TokenKind.Keyword, "if")) then
		local condition = self:expression(scope);
		expect(self, TokenKind.Keyword, "then");
		local body = self:block(scope, currentLoop);

		local elseifs = {};
		-- Elseifs
		while(consume(self, TokenKind.Keyword, "elseif")) do
			local condition = self:expression(scope);
			expect(self, TokenKind.Keyword, "then");
			local body = self:block(scope, currentLoop);

			table.insert(elseifs, {
				condition = condition,
				body = body,
			});
		end

		local elsebody = nil;
		-- Else
		if(consume(self, TokenKind.Keyword, "else")) then
			elsebody = self:block(scope, currentLoop);
		end

		expect(self, TokenKind.Keyword, "end");

		return Ast.IfStatement(condition, body, elseifs, elsebody);
	end

	-- Function Declaration
	if(consume(self, TokenKind.Keyword, "function")) then
		-- TODO: Parse Function Declaration Name
		local obj = self:funcName(scope);
		local baseScope = obj.scope;
		local baseId = obj.id;
		local indices = obj.indices;

		local funcScope = Scope:new(scope);

		expect(self, TokenKind.Symbol, "(");
		local args = self:functionArgList(funcScope);
		expect(self, TokenKind.Symbol, ")");

		if(obj.passSelf) then
			local id = funcScope:addVariable("self", obj.token);
			table.insert(args, 1, Ast.VariableExpression(funcScope, id));
		end

		local body = self:block(nil, false, funcScope);
		expect(self, TokenKind.Keyword, "end");

		return Ast.FunctionDeclaration(baseScope, baseId, indices, args, body);
	end

	-- Local Function or Variable Declaration
	if(consume(self, TokenKind.Keyword, "local")) then
		-- Local Function Declaration
		if(consume(self, TokenKind.Keyword, "function")) then
			local ident = expect(self, TokenKind.Ident);
			local name = ident.value;

			local id = scope:addVariable(name, ident);
			local funcScope = Scope:new(scope);

			expect(self, TokenKind.Symbol, "(");
			local args = self:functionArgList(funcScope);
			expect(self, TokenKind.Symbol, ")");

			local body = self:block(nil, false, funcScope);
			expect(self, TokenKind.Keyword, "end");

			return Ast.LocalFunctionDeclaration(scope, id, args, body);
		end

		-- Local Variable Declaration
		local ids = self:nameList(scope);
		local expressions = {};
		if(consume(self, TokenKind.Symbol, "=")) then
			expressions = self:exprList(scope);
		end

		-- Variables can only be reffered to in the next statement, so the id's are enabled after the expressions have been parsed
		self:enableNameList(scope, ids);

		if(#expressions > #ids) then
			logger:warn(generateWarning(peek(self, -1), string.format("assigning %d values to %d variable" .. ((#ids > 1 and "s") or ""), #expressions, #ids)));
		elseif(#ids > #expressions and #expressions > 0 and not ASSIGNMENT_NO_WARN_LOOKUP[expressions[#expressions].kind]) then
			logger:warn(generateWarning(peek(self, -1), string.format("assigning %d value" .. ((#expressions > 1 and "s") or "") ..
				" to %d variables initializes extra variables with nil, add a nil value to silence", #expressions, #ids)));
		end
		return Ast.LocalVariableDeclaration(scope, ids, expressions);
	end

	-- For Statement
	if(consume(self, TokenKind.Keyword, "for")) then
		-- Normal for Statement
		if(is(self, TokenKind.Symbol, "=", 1)) then
			local forScope = Scope:new(scope);

			local ident = expect(self, TokenKind.Ident);
			local varId = forScope:addDisabledVariable(ident.value, ident);

			expect(self, TokenKind.Symbol, "=");
			local initialValue = self:expression(scope);

			expect(self, TokenKind.Symbol, ",");
			local finalValue = self:expression(scope);
			local incrementBy = Ast.NumberExpression(1);
			if(consume(self, TokenKind.Symbol, ",")) then
				incrementBy = self:expression(scope);
			end

			local stat = Ast.ForStatement(forScope, varId, initialValue, finalValue, incrementBy, nil, scope);
			forScope:enableVariable(varId);
			expect(self, TokenKind.Keyword, "do");
			stat.body = self:block(nil, stat, forScope);
			expect(self, TokenKind.Keyword, "end");
			return stat;
		end

		-- For ... in ... statement
		local forScope = Scope:new(scope);

		local ids = self:nameList(forScope);
		expect(self, TokenKind.Keyword, "in");
		local expressions = self:exprList(scope);
		-- Enable Ids after Expression Parsing so that code like this works:
		--	local z = {10,20}
		--	for y,z in ipairs(z) do
		--		print(y, z);
		-- 	end
		self:enableNameList(forScope, ids);
		expect(self, TokenKind.Keyword, "do");
		local stat = Ast.ForInStatement(forScope, ids, expressions, nil, scope);
		stat.body = self:block(nil, stat, forScope);
		expect(self, TokenKind.Keyword, "end");

		return stat;
	end

	local expr = self:primaryExpression(scope);
	-- Variable Assignment or Function Call
	if expr then
		-- Function Call Statement
		if(expr.kind == AstKind.FunctionCallExpression) then
			return Ast.FunctionCallStatement(expr.base, expr.args);
		end

		-- Function Call Statement passing self
		if(expr.kind == AstKind.PassSelfFunctionCallExpression) then
			return Ast.PassSelfFunctionCallStatement(expr.base, expr.passSelfFunctionName, expr.args);
		end

		-- Variable Assignment
		if(expr.kind == AstKind.IndexExpression or expr.kind == AstKind.VariableExpression) then
			if(expr.kind == AstKind.IndexExpression) then
				expr.kind = AstKind.AssignmentIndexing
			end
			if(expr.kind == AstKind.VariableExpression) then
				expr.kind = AstKind.AssignmentVariable
			end

			if(self.luaVersion == LuaVersion.LuaU) then
				-- LuaU Compound Assignment
				if(consume(self, TokenKind.Symbol, "+=")) then
					local rhs = self:expression(scope);
					return Ast.CompoundAddStatement(expr, rhs);
				end

				if(consume(self, TokenKind.Symbol, "-=")) then
					local rhs = self:expression(scope);
					return Ast.CompoundSubStatement(expr, rhs);
				end

				if(consume(self, TokenKind.Symbol, "*=")) then
					local rhs = self:expression(scope);
					return Ast.CompoundMulStatement(expr, rhs);
				end

				if(consume(self, TokenKind.Symbol, "/=")) then
					local rhs = self:expression(scope);
					return Ast.CompoundDivStatement(expr, rhs);
				end

				if(consume(self, TokenKind.Symbol, "%=")) then
					local rhs = self:expression(scope);
					return Ast.CompoundModStatement(expr, rhs);
				end

				if(consume(self, TokenKind.Symbol, "^=")) then
					local rhs = self:expression(scope);
					return Ast.CompoundPowStatement(expr, rhs);
				end

				if(consume(self, TokenKind.Symbol, "..=")) then
					local rhs = self:expression(scope);
					return Ast.CompoundConcatStatement(expr, rhs);
				end
			end

			local lhs = {
				expr
			}

			while consume(self, TokenKind.Symbol, ",") do
				expr = self:primaryExpression(scope);

				if(not expr) then
					if self.disableLog then error() end;
					logger:error(generateError(self, string.format("expected a valid assignment statement lhs part but got nil")));
				end

				if(expr.kind == AstKind.IndexExpression or expr.kind == AstKind.VariableExpression) then
					if(expr.kind == AstKind.IndexExpression) then
						expr.kind = AstKind.AssignmentIndexing
					end
					if(expr.kind == AstKind.VariableExpression) then
						expr.kind = AstKind.AssignmentVariable
					end
					table.insert(lhs, expr);
				else
					if self.disableLog then error() end;
					logger:error(generateError(self, string.format("expected a valid assignment statement lhs part but got <%s>", expr.kind)));
				end
			end

			expect(self, TokenKind.Symbol, "=");

			local rhs = self:exprList(scope);

			return Ast.AssignmentStatement(lhs, rhs);
		end

		if self.disableLog then error() end;
		logger:error(generateError(self, "expressions are not valid statements!"));
	end

	return nil;
end

function Parser:primaryExpression(scope)
	local i = self.index;
	local s = self;
	self.disableLog = true;
	local status, val = pcall(self.expressionFunctionCall, self, scope);
	self.disableLog = false;
	if(status) then
		return val;
	else
		self.index = i;
		return nil;
	end
end

-- List of expressions Seperated by a comma
function Parser:exprList(scope)
	local expressions = {
		self:expression(scope)
	};
	while(consume(self, TokenKind.Symbol, ",")) do
		table.insert(expressions, self:expression(scope));
	end
	return expressions;
end

-- list of local variable names
function Parser:nameList(scope)
	local ids = {};

	local ident = expect(self, TokenKind.Ident);
	local id = scope:addDisabledVariable(ident.value, ident);
	table.insert(ids, id);

	while(consume(self, TokenKind.Symbol, ",")) do
		ident = expect(self, TokenKind.Ident);
		id = scope:addDisabledVariable(ident.value, ident);
		table.insert(ids, id);
	end

	return ids;
end

function Parser:enableNameList(scope, list)
	for i, id in ipairs(list) do
		scope:enableVariable(id);
	end
end


-- function name
function Parser:funcName(scope)
	local ident = expect(self, TokenKind.Ident);
	local baseName = ident.value;

	local baseScope, baseId = scope:resolve(baseName);

	local indices = {};
	local passSelf = false;
	while(consume(self, TokenKind.Symbol, ".")) do
		table.insert(indices, expect(self, TokenKind.Ident).value);
	end

	if(consume(self, TokenKind.Symbol, ":")) then
		table.insert(indices, expect(self, TokenKind.Ident).value);
		passSelf = true;
	end

	return {
		scope = baseScope,
		id = baseId,
		indices = indices,
		passSelf = passSelf,
		token = ident,
	};
end

-- Expression
function Parser:expression(scope)
	return self:expressionOr(scope);
end

function Parser:expressionOr(scope)
	local lhs = self:expressionAnd(scope);

	if(consume(self, TokenKind.Keyword, "or")) then
		local rhs = self:expressionOr(scope);
		return Ast.OrExpression(lhs, rhs, true);
	end

	return lhs;
end

function Parser:expressionAnd(scope)
	local lhs = self:expressionComparision(scope);

	if(consume(self, TokenKind.Keyword, "and")) then
		local rhs = self:expressionAnd(scope);
		return Ast.AndExpression(lhs, rhs, true);
	end

	return lhs;
end

function Parser:expressionComparision(scope)
	local curr = self:expressionStrCat(scope);
	repeat
		local found = false;
		if(consume(self, TokenKind.Symbol, "<")) then
			local rhs = self:expressionStrCat(scope);
			curr = Ast.LessThanExpression(curr, rhs, true);
			found = true;
		end

		if(consume(self, TokenKind.Symbol, ">")) then
			local rhs = self:expressionStrCat(scope);
			curr = Ast.GreaterThanExpression(curr, rhs, true);
			found = true;
		end

		if(consume(self, TokenKind.Symbol, "<=")) then
			local rhs = self:expressionStrCat(scope);
			curr = Ast.LessThanOrEqualsExpression(curr, rhs, true);
			found = true;
		end

		if(consume(self, TokenKind.Symbol, ">=")) then
			local rhs = self:expressionStrCat(scope);
			curr = Ast.GreaterThanOrEqualsExpression(curr, rhs, true);
			found = true;
		end

		if(consume(self, TokenKind.Symbol, "~=")) then
			local rhs = self:expressionStrCat(scope);
			curr = Ast.NotEqualsExpression(curr, rhs, true);
			found = true;
		end

		if(consume(self, TokenKind.Symbol, "==")) then
			local rhs = self:expressionStrCat(scope);
			curr = Ast.EqualsExpression(curr, rhs, true);
			found = true;
		end
	until not found;

	return curr;
end

function Parser:expressionStrCat(scope)
	local lhs = self:expressionAddSub(scope);

	if(consume(self, TokenKind.Symbol, "..")) then
		local rhs = self:expressionStrCat(scope);
		return Ast.StrCatExpression(lhs, rhs, true);
	end

	return lhs;
end

function Parser:expressionAddSub(scope)
	local curr = self:expressionMulDivMod(scope);

	repeat
		local found = false;
		if(consume(self, TokenKind.Symbol, "+")) then
			local rhs = self:expressionMulDivMod(scope);
			curr = Ast.AddExpression(curr, rhs, true);
			found = true;
		end

		if(consume(self, TokenKind.Symbol, "-")) then
			local rhs = self:expressionMulDivMod(scope);
			curr = Ast.SubExpression(curr, rhs, true);
			found = true;
		end
	until not found;


	return curr;
end

function Parser:expressionMulDivMod(scope)
	local curr = self:expressionUnary(scope);

	repeat
		local found = false;
		if(consume(self, TokenKind.Symbol, "*")) then
			local rhs = self:expressionUnary(scope);
			curr = Ast.MulExpression(curr, rhs, true);
			found = true;
		end

		if(consume(self, TokenKind.Symbol, "/")) then
			local rhs = self:expressionUnary(scope);
			curr = Ast.DivExpression(curr, rhs, true);
			found = true;
		end

		if(consume(self, TokenKind.Symbol, "%")) then
			local rhs = self:expressionUnary(scope);
			curr = Ast.ModExpression(curr, rhs, true);
			found = true;
		end
	until not found;

	return curr;
end

function Parser:expressionUnary(scope)
	if(consume(self, TokenKind.Keyword, "not")) then
		local rhs = self:expressionUnary(scope);
		return Ast.NotExpression(rhs, true);
	end

	if(consume(self, TokenKind.Symbol, "#")) then
		local rhs = self:expressionUnary(scope);
		return Ast.LenExpression(rhs, true);
	end

	if(consume(self, TokenKind.Symbol, "-")) then
		local rhs = self:expressionUnary(scope);
		return Ast.NegateExpression(rhs, true);
	end

	return self:expressionPow(scope);
end

function Parser:expressionPow(scope)
	local lhs = self:tableOrFunctionLiteral(scope);

	if(consume(self, TokenKind.Symbol, "^")) then
		-- Allow unary operators on the rhs (e.g. 2 ^ #x, 2 ^ -x) while preserving right-associativity. ~ SpinnySpiwal
		local rhs = self:expressionUnary(scope);
		return Ast.PowExpression(lhs, rhs, true);
	end

	return lhs;
end

-- Table Literals and Function Literals cannot directly be called or indexed
function Parser:tableOrFunctionLiteral(scope)

	if(is(self, TokenKind.Symbol, "{")) then
		return self:tableConstructor(scope);
	end

	if(is(self, TokenKind.Keyword, "function")) then
		return self:expressionFunctionLiteral(scope);
	end

	return self:expressionFunctionCall(scope);
end

function Parser:expressionFunctionLiteral(parentScope)
	local scope = Scope:new(parentScope);

	expect(self, TokenKind.Keyword, "function");

	expect(self, TokenKind.Symbol, "(");
	local args = self:functionArgList(scope);
	expect(self, TokenKind.Symbol, ")");

	local body = self:block(nil, false, scope);
	expect(self, TokenKind.Keyword, "end");

	return Ast.FunctionLiteralExpression(args, body);
end

function Parser:functionArgList(scope)
	local args = {};
	if(consume(self, TokenKind.Symbol, "...")) then
		table.insert(args, Ast.VarargExpression());
		return args;
	end

	if(is(self, TokenKind.Ident)) then
		local ident = get(self);
		local name = ident.value;

		local id = scope:addVariable(name, ident);
		table.insert(args, Ast.VariableExpression(scope, id));

		while(consume(self, TokenKind.Symbol, ",")) do
			if(consume(self, TokenKind.Symbol, "...")) then
				table.insert(args, Ast.VarargExpression());
				return args;
			end

			ident = get(self);
			name = ident.value;

			id = scope:addVariable(name, ident);
			table.insert(args, Ast.VariableExpression(scope, id));
		end
	end

	return args;
end

function Parser:expressionFunctionCall(scope, base)
	base = base or self:expressionIndex(scope);

	if(not (base and (CALLABLE_PREFIX_EXPRESSION_LOOKUP[base.kind] or base.isParenthesizedExpression))) then
		return base;
	end

	-- Normal Function Call
	local args = {};
	if(is(self, TokenKind.String)) then
		args = {
			Ast.StringExpression(get(self).value),
		};
	elseif(is(self, TokenKind.Symbol, "{")) then
		args = {
			self:tableConstructor(scope),
		};
	elseif(consume(self, TokenKind.Symbol, "(")) then
		if(not is(self, TokenKind.Symbol, ")")) then
			args = self:exprList(scope);
		end
		expect(self, TokenKind.Symbol, ")");
	else
		return base;
	end

	local node = Ast.FunctionCallExpression(base, args);

	-- the result of a function call can be indexed
	if(is(self, TokenKind.Symbol, ".") or is(self, TokenKind.Symbol, "[") or is(self, TokenKind.Symbol, ":")) then
		return self:expressionIndex(scope, node);
	end

	-- The result of a function call can be a function that is again called
	if(is(self, TokenKind.Symbol, "(") or is(self, TokenKind.Symbol, "{") or is(self, TokenKind.String)) then
		return self:expressionFunctionCall(scope, node);
	end

	return node;
end

function Parser:expressionIndex(scope, base)
	base = base or self:expressionLiteral(scope);

	-- Parse Indexing Expressions
	while(consume(self, TokenKind.Symbol, "[")) do
		local expr = self:expression(scope);
		expect(self, TokenKind.Symbol, "]");
		base = Ast.IndexExpression(base, expr);
	end

	-- Parse Indexing Expressions
	while consume(self, TokenKind.Symbol, ".") do
		local ident = expect(self, TokenKind.Ident);
		base = Ast.IndexExpression(base, Ast.StringExpression(ident.value));

		while(consume(self, TokenKind.Symbol, "[")) do
			local expr = self:expression(scope);
			expect(self, TokenKind.Symbol, "]");
			base = Ast.IndexExpression(base, expr);
		end
	end

	-- Function Passing self
	if(consume(self, TokenKind.Symbol, ":")) then
		local passSelfFunctionName = expect(self, TokenKind.Ident).value;
		local args = {};
		if(is(self, TokenKind.String)) then
			args = {
				Ast.StringExpression(get(self).value),
			};
		elseif(is(self, TokenKind.Symbol, "{")) then
			args = {
				self:tableConstructor(scope),
			};
		else
			expect(self, TokenKind.Symbol, "(");
			if(not is(self, TokenKind.Symbol, ")")) then
				args = self:exprList(scope);
			end
			expect(self, TokenKind.Symbol, ")");
		end

		local node = Ast.PassSelfFunctionCallExpression(base, passSelfFunctionName, args);

		-- the result of a function call can be indexed
		if(is(self, TokenKind.Symbol, ".") or is(self, TokenKind.Symbol, "[") or is(self, TokenKind.Symbol, ":")) then
			return self:expressionIndex(scope, node);
		end

		-- The result of a function call can be a function that is again called
		if(is(self, TokenKind.Symbol, "(") or is(self, TokenKind.Symbol, "{") or is(self, TokenKind.String)) then
			return self:expressionFunctionCall(scope, node);
		end

		return node
	end

	-- The result of a function call can be a function that is again called
	if(is(self, TokenKind.Symbol, "(") or is(self, TokenKind.Symbol, "{") or is(self, TokenKind.String)) then
		return self:expressionFunctionCall(scope, base);
	end

	return base;
end

function Parser:expressionLiteral(scope)
	-- () expression
	if(consume(self, TokenKind.Symbol, "(")) then
		local expr = self:expression(scope);
		expect(self, TokenKind.Symbol, ")");
		if expr then
			expr.isParenthesizedExpression = true;
		end
		return expr;
	end

	-- String Literal
	if(is(self, TokenKind.String)) then
		return Ast.StringExpression(get(self).value);
	end

	-- Number Literal
	if(is(self, TokenKind.Number)) then
		return Ast.NumberExpression(get(self).value);
	end

	-- True Literal
	if(consume(self, TokenKind.Keyword, "true")) then
		return Ast.BooleanExpression(true);
	end

	-- False Literal
	if(consume(self, TokenKind.Keyword, "false")) then
		return Ast.BooleanExpression(false);
	end

	-- Nil Literal
	if(consume(self, TokenKind.Keyword, "nil")) then
		return Ast.NilExpression();
	end

	-- Vararg Literal
	if(consume(self, TokenKind.Symbol, "...")) then
		return Ast.VarargExpression();
	end

	-- Variable
	if(is(self, TokenKind.Ident)) then
		local ident = get(self);
		local name = ident.value;

		local scope, id = scope:resolve(name);
		return Ast.VariableExpression(scope, id);
	end

	-- IfElse
	if(LuaVersion.LuaU) then
		if(consume(self, TokenKind.Keyword, "if")) then
			local condition = self:expression(scope);
			expect(self, TokenKind.Keyword, "then");
			local true_value = self:expression(scope);

			local elseifs = {}
			while(consume(self, TokenKind.Keyword, "elseif")) do
				local elseif_condition = self:expression(scope);
				expect(self, TokenKind.Keyword, "then");
				local elseif_value = self:expression(scope);

				table.insert(elseifs, {
					condition = elseif_condition,
					value = elseif_value
				});
			end

			expect(self, TokenKind.Keyword, "else");
			local false_value = self:expression(scope);

			return Ast.IfElseExpression(condition, true_value, elseifs, false_value);
		end
	end

	if(self.disableLog) then error() end
	logger:error(generateError(self, "Unexpected Token \"" .. peek(self).source .. "\". Expected a Expression!"))
end

function Parser:tableConstructor(scope)
	-- TODO: Parse Table Literals
	local entries = {};

	expect(self, TokenKind.Symbol, "{");

	while (not consume(self, TokenKind.Symbol, "}")) do
		if(consume(self, TokenKind.Symbol, "[")) then
			local key = self:expression(scope);
			expect(self, TokenKind.Symbol, "]");
			expect(self, TokenKind.Symbol, "=");
			local value = self:expression(scope);
			table.insert(entries, Ast.KeyedTableEntry(key, value));
		elseif(is(self, TokenKind.Ident, 0) and is(self, TokenKind.Symbol, "=", 1)) then
			local key = Ast.StringExpression(get(self).value);
			expect(self, TokenKind.Symbol, "=");
			local value = self:expression(scope);
			table.insert(entries, Ast.KeyedTableEntry(key, value));
		else
			local value = self:expression(scope);
			table.insert(entries, Ast.TableEntry(value));
		end


		if (not consume(self, TokenKind.Symbol, ";") and not consume(self, TokenKind.Symbol, ",") and not is(self, TokenKind.Symbol, "}")) then
			if self.disableLog then error() end
			logger:error(generateError(self, "expected a \";\" or a \",\""));
		end
	end

	return Ast.TableConstructorExpression(entries);
end

return Parser
]==]
FILES["prometheus.visitast"] = [==[-- This Script is Part of the Prometheus Obfuscator by levno-710
--
-- visitast.lua
--
-- This Script provides a utility function for visiting each node of an AST.

local Ast = require("prometheus.ast");
local util = require("prometheus.util");

local AstKind = Ast.AstKind;
local lookupify = util.lookupify;

local visitAst, visitBlock, visitStatement, visitExpression;

function visitAst(ast, previsit, postvisit, data)
	ast.isAst = true;
	data = data or {};
	data.scopeStack = {};
	data.functionData = {
		depth = 0;
		scope = ast.body.scope;
		node = ast;
	};
	data.scope = ast.globalScope;
	data.globalScope = ast.globalScope;
	if(type(previsit) == "function") then
		local node, skip = previsit(ast, data);
		ast = node or ast;
		if skip then
			return ast;
		end
	end

	-- Is Function Block because global scope is treated like a Function
	visitBlock(ast.body, previsit, postvisit, data, true);

	if(type(postvisit) == "function") then
		ast = postvisit(ast, data) or ast;
	end
	return ast;
end

local compundStats = lookupify{
	AstKind.CompoundAddStatement,
	AstKind.CompoundSubStatement,
	AstKind.CompoundMulStatement,
	AstKind.CompoundDivStatement,
	AstKind.CompoundModStatement,
	AstKind.CompoundPowStatement,
	AstKind.CompoundConcatStatement,
}

function visitBlock(block, previsit, postvisit, data, isFunctionBlock)
	block.isBlock = true;
	block.isFunctionBlock = isFunctionBlock or false;
	data.scope = block.scope;
	local parentBlockData = data.blockData;
	data.blockData = {};
	table.insert(data.scopeStack, block.scope);
	if(type(previsit) == "function") then
		local node, skip = previsit(block, data);
		block = node or block;
		if skip then
			data.scope = table.remove(data.scopeStack);
			return block
		end
	end

	local i = 1;
	while i <= #block.statements do
		local statement = table.remove(block.statements, i);
		i = i - 1;
		local returnedStatements = {visitStatement(statement, previsit, postvisit, data)};
		for j, statement in ipairs(returnedStatements) do
			i = i + 1;
			table.insert(block.statements, i, statement);
		end
		i = i + 1;
	end

	if(type(postvisit) == "function") then
		block = postvisit(block, data) or block;
	end
	data.scope = table.remove(data.scopeStack);
	data.blockData = parentBlockData;
	return block;
end

function visitStatement(statement, previsit, postvisit, data)
	statement.isStatement = true;
	if(type(previsit) == "function") then
		local node, skip = previsit(statement, data);
		statement = node or statement;
		if skip then
			return statement;
		end
	end

	-- Visit Child Nodes of Statement
	if(statement.kind == AstKind.ReturnStatement) then
		for i, expression in ipairs(statement.args) do
			statement.args[i] = visitExpression(expression, previsit, postvisit, data);
		end
	elseif(statement.kind == AstKind.PassSelfFunctionCallStatement or statement.kind == AstKind.FunctionCallStatement) then
		statement.base = visitExpression(statement.base, previsit, postvisit, data);
		for i, expression in ipairs(statement.args) do
			statement.args[i] = visitExpression(expression, previsit, postvisit, data);
		end
	elseif(statement.kind == AstKind.AssignmentStatement) then
		for i, primaryExpr in ipairs(statement.lhs) do
			statement.lhs[i] = visitExpression(primaryExpr, previsit, postvisit, data);
		end
		for i, expression in ipairs(statement.rhs) do
			statement.rhs[i] = visitExpression(expression, previsit, postvisit, data);
		end
	elseif(statement.kind == AstKind.FunctionDeclaration or statement.kind == AstKind.LocalFunctionDeclaration) then
		local parentFunctionData = data.functionData;
		data.functionData = {
			depth = parentFunctionData.depth + 1;
			scope = statement.body.scope;
			node = statement;
		};
		statement.body = visitBlock(statement.body, previsit, postvisit, data, true);
		data.functionData = parentFunctionData;
	elseif(statement.kind == AstKind.DoStatement) then
		statement.body = visitBlock(statement.body, previsit, postvisit, data, false);
	elseif(statement.kind == AstKind.WhileStatement) then
		statement.condition = visitExpression(statement.condition, previsit, postvisit, data);
		statement.body = visitBlock(statement.body, previsit, postvisit, data, false);
	elseif(statement.kind == AstKind.RepeatStatement) then
		statement.body = visitBlock(statement.body, previsit, postvisit, data);
		statement.condition = visitExpression(statement.condition, previsit, postvisit, data);
	elseif(statement.kind == AstKind.ForStatement) then
		statement.initialValue = visitExpression(statement.initialValue, previsit, postvisit, data);
		statement.finalValue = visitExpression(statement.finalValue, previsit, postvisit, data);
		statement.incrementBy = visitExpression(statement.incrementBy, previsit, postvisit, data);
		statement.body = visitBlock(statement.body, previsit, postvisit, data, false);
	elseif(statement.kind == AstKind.ForInStatement) then
		for i, expression in ipairs(statement.expressions) do
			statement.expressions[i] = visitExpression(expression, previsit, postvisit, data);
		end
		statement.body = visitBlock(statement.body, previsit, postvisit, data, false);
	elseif(statement.kind == AstKind.IfStatement) then
		statement.condition = visitExpression(statement.condition, previsit, postvisit, data);
		statement.body = visitBlock(statement.body, previsit, postvisit, data, false);
		for i, eif in ipairs(statement.elseifs) do
			eif.condition = visitExpression(eif.condition, previsit, postvisit, data);
			eif.body = visitBlock(eif.body, previsit, postvisit, data, false);
		end
		if(statement.elsebody) then
			statement.elsebody = visitBlock(statement.elsebody, previsit, postvisit, data, false);
		end
	elseif(statement.kind == AstKind.LocalVariableDeclaration) then
		for i, expression in ipairs(statement.expressions) do
			statement.expressions[i] = visitExpression(expression, previsit, postvisit, data);
		end
	elseif compundStats[statement.kind] then
		statement.lhs = visitExpression(statement.lhs, previsit, postvisit, data);
		statement.rhs = visitExpression(statement.rhs, previsit, postvisit, data);
	end

	if(type(postvisit) == "function") then
		local statements = {postvisit(statement, data)};
		if #statements > 0 then
			return unpack(statements);
		end
	end

	return statement;
end

local binaryExpressions = lookupify{
	AstKind.OrExpression,
	AstKind.AndExpression,
	AstKind.LessThanExpression,
	AstKind.GreaterThanExpression,
	AstKind.LessThanOrEqualsExpression,
	AstKind.GreaterThanOrEqualsExpression,
	AstKind.NotEqualsExpression,
	AstKind.EqualsExpression,
	AstKind.StrCatExpression,
	AstKind.AddExpression,
	AstKind.SubExpression,
	AstKind.MulExpression,
	AstKind.DivExpression,
	AstKind.ModExpression,
	AstKind.PowExpression,
}
function visitExpression(expression, previsit, postvisit, data)
	expression.isExpression = true;
	if(type(previsit) == "function") then
		local node, skip = previsit(expression, data);
		expression = node or expression;
		if skip then
			return expression;
		end
	end

	if(binaryExpressions[expression.kind]) then
		expression.lhs = visitExpression(expression.lhs, previsit, postvisit, data);
		expression.rhs = visitExpression(expression.rhs, previsit, postvisit, data);
	end

	if(expression.kind == AstKind.NotExpression or expression.kind == AstKind.NegateExpression or expression.kind == AstKind.LenExpression) then
		expression.rhs = visitExpression(expression.rhs, previsit, postvisit, data);
	end

	if(expression.kind == AstKind.PassSelfFunctionCallExpression or expression.kind == AstKind.FunctionCallExpression) then
		expression.base = visitExpression(expression.base, previsit, postvisit, data);
		for i, arg in ipairs(expression.args) do
			expression.args[i] = visitExpression(arg, previsit, postvisit, data);
		end
	end

	if(expression.kind == AstKind.FunctionLiteralExpression) then
		local parentFunctionData = data.functionData;
		data.functionData = {
			depth = parentFunctionData.depth + 1;
			scope = expression.body.scope;
			node = expression;
		};
		expression.body = visitBlock(expression.body, previsit, postvisit, data, true);
		data.functionData = parentFunctionData;
	end

	if(expression.kind == AstKind.TableConstructorExpression) then
		for i, entry in ipairs(expression.entries) do
			if entry.kind == AstKind.KeyedTableEntry then
				entry.key = visitExpression(entry.key, previsit, postvisit, data);
			end
			entry.value = visitExpression(entry.value, previsit, postvisit, data);
		end
	end

	if(expression.kind == AstKind.IndexExpression or expression.kind == AstKind.AssignmentIndexing) then
		expression.base = visitExpression(expression.base, previsit, postvisit, data);
		expression.index = visitExpression(expression.index, previsit, postvisit, data);
	end
	if(expression.kind == AstKind.IfElseExpression) then
		expression.condition = visitExpression(expression.condition, previsit, postvisit, data);
		expression.true_value = visitExpression(expression.true_value, previsit, postvisit, data);
		for i, elif in pairs(expression.elseifs) do
			elif.condition = visitExpression(elif.condition, previsit, postvisit, data);
			elif.value = visitExpression(elif.value, previsit, postvisit, data);
		end
		expression.false_value = visitExpression(expression.false_value, previsit, postvisit, data);
	end

	if(type(postvisit) == "function") then
		expression = postvisit(expression, data) or expression;
	end
	return expression;
end

return visitAst;
]==]
FILES["prometheus.scope"] = [==[-- This Script is Part of the Prometheus Obfuscator by levno-710
--
-- scope.lua
--
-- This Script provides a class for the Scope of a Lua Script

local logger = require("logger");
local config = require("config");

local Scope = {};

local scopeI = 0;
local function nextName()
	scopeI = scopeI + 1;
	return "local_scope_" .. tostring(scopeI);
end

local function generateWarning(token, message)
	return "Warning at Position " .. tostring(token.line) .. ":" .. tostring(token.linePos) .. ", " .. message;
end

-- Create a new Local Scope
function Scope:new(parentScope, name)
	local scope = {
		isGlobal = false,
		parentScope = parentScope,
		variables = {},
		referenceCounts = {};
		variablesLookup = {},
		variablesFromHigherScopes = {},
		skipIdLookup = {};
		name = name or nextName(),
		children = {},
		level = parentScope.level and (parentScope.level + 1) or 1;
	}

	setmetatable(scope, self);
	self.__index = self;
	parentScope:addChild(scope);
	return scope;
end

-- Create a new Global Scope
function Scope:newGlobal()
	local scope = {
		isGlobal = true,
		parentScope = nil,
		variables = {},
		variablesLookup = {};
		referenceCounts = {};
		skipIdLookup = {};
		name = "global_scope",
		children = {},
		level = 0,
	};

	setmetatable(scope, self);
	self.__index = self;

	return scope;
end

-- Returns the Parent Scope
function Scope:getParent(parentScope)
	return self.parentScope;
end

function Scope:setParent(parentScope)
	self.parentScope:removeChild(self);
	parentScope:addChild(self);
	self.parentScope = parentScope;
	self.level = parentScope.level + 1;
end

local next_name_i = 1;
-- Adds a Variable to the scope and returns the variable id, if no name is passed then a name is generated
function Scope:addVariable(name, token)
	if (not name) then
		name = string.format("%s%i", config.IdentPrefix, next_name_i);
		next_name_i = next_name_i + 1;
	end

	if self.variablesLookup[name] ~= nil then
		if(token) then
			logger:warn(generateWarning(token, "the variable \"" .. name .. "\" is already defined in that scope"));
		else
			logger:error(string.format("A variable with the name \"%s\" was already defined, you should have no variables starting with \"%s\"", name, config.IdentPrefix));
		end

		--return self.variablesLookup[name];
	end

	table.insert(self.variables, name);
	local id = #self.variables;
	self.variablesLookup[name] = id;
	return id;
end

function Scope:enableVariable(id)
	local name = self.variables[id];
	self.variablesLookup[name] = id;
end

function Scope:addDisabledVariable(name, token)
	if (not name) then
		name = string.format("%s%i", config.IdentPrefix, next_name_i);
		next_name_i = next_name_i + 1;
	end

	if self.variablesLookup[name] ~= nil then
		if(token) then
			logger:warn(generateWarning(token, "the variable \"" .. name .. "\" is already defined in that scope"));
		else
			logger:warn(string.format("a variable with the name \"%s\" was already defined", name));
		end

		--return self.variablesLookup[name];
	end

	table.insert(self.variables, name);
	local id = #self.variables;
	return id;
end

function Scope:addIfNotExists(id)
	if(not self.variables[id]) then
		local name = string.format("%s%i", config.IdentPrefix, next_name_i);
		next_name_i = next_name_i + 1;
		self.variables[id] = name;
		self.variablesLookup[name] = id;
	end
	return id;
end

-- Returns wether the variable is defined in this Scope
function Scope:hasVariable(name)
	if(self.isGlobal) then
		if self.variablesLookup[name] == nil then
			self:addVariable(name);
		end
		return true;
	end
	return self.variablesLookup[name] ~= nil;
end

-- Get List of all Variables defined in this Scope
function Scope:getVariables()
	return self.variables;
end

function Scope:resetReferences(id)
	self.referenceCounts[id] = 0;
end

function Scope:getReferences(id)
	return self.referenceCounts[id] or 0;
end

function Scope:removeReference(id)
	self.referenceCounts[id] = (self.referenceCounts[id] or 0) - 1;
end

function Scope:addReference(id)
	self.referenceCounts[id] = (self.referenceCounts[id] or 0) + 1;
end

-- Resolve the scope of a variable by name
function Scope:resolve(name)
	if(self:hasVariable(name)) then
		return self, self.variablesLookup[name];
	end
	assert(self.parentScope, "No Global Variable Scope was Created! This should not be Possible!");
	local scope, id = self.parentScope:resolve(name);
	self:addReferenceToHigherScope(scope, id, nil, true);
	return scope, id;
end

function Scope:resolveGlobal(name)
	if(self.isGlobal and self:hasVariable(name)) then
		return self, self.variablesLookup[name];
	end
	assert(self.parentScope, "No Global Variable Scope was Created! This should not be Possible!");
	local scope, id = self.parentScope:resolveGlobal(name);
	self:addReferenceToHigherScope(scope, id, nil, true);
	return scope, id;
end

-- Returns the name of an Variable by id - this is used for unparsing
function Scope:getVariableName(id)
	return self.variables[id];
end

-- Remove A Variable from this Scope
function Scope:removeVariable(id)
	local name = self.variables[id];
	self.variables[id] = nil;
	self.variablesLookup[name] = nil;
	self.skipIdLookup[id] = true;
end

-- Add a Children Scope
function Scope:addChild(scope)
	-- This will add all References from that Scope to higher Scopes. Note that the higher scopes may only be global
	for scope, ids in pairs(scope.variablesFromHigherScopes) do
		for id, count in pairs(ids) do
			if count and count > 0 then
				self:addReferenceToHigherScope(scope, id, count);
			end
		end
	end
	table.insert(self.children, scope);
end

function Scope:clearReferences()
	self.referenceCounts = {};
	self.variablesFromHigherScopes = {};
end

function Scope:removeChild(child)
	for i, v in ipairs(self.children) do
		if(v == child) then
			-- This will add all References from that Scope to higher Scopes. Note that the higher scopes may only be global
			for scope, ids in pairs(v.variablesFromHigherScopes) do
				for id, count in pairs(ids) do
					if count and count > 0 then
						self:removeReferenceToHigherScope(scope, id, count);
					end
				end
			end
			return table.remove(self.children, i);
		end
	end
end

function Scope:getMaxId()
	return #self.variables;
end

function Scope:addReferenceToHigherScope(scope, id, n, b)
	n = n or 1;
	if self.isGlobal then
		if not scope.isGlobal then
			logger:error(string.format("Could not resolve Scope \"%s\"", scope.name))
		end
		return
	end
	if scope == self then
		self.referenceCounts[id] = (self.referenceCounts[id] or 0) + n;
		return
	end
	if not self.variablesFromHigherScopes[scope] then
		self.variablesFromHigherScopes[scope] = {};
	end
	local scopeReferences = self.variablesFromHigherScopes[scope];
	if scopeReferences[id] then
		scopeReferences[id] = scopeReferences[id] + n;
	else
		scopeReferences[id] = n;
	end
	if not b then
		self.parentScope:addReferenceToHigherScope(scope, id, n);
	end
end

function Scope:removeReferenceToHigherScope(scope, id, n, b)
	n = n or 1;
	if self.isGlobal then
		return
	end
	if scope == self then
		self.referenceCounts[id] = (self.referenceCounts[id] or 0) - n;
		return
	end
	if not self.variablesFromHigherScopes[scope] then
		self.variablesFromHigherScopes[scope] = {};
	end
	local scopeReferences = self.variablesFromHigherScopes[scope];
	if scopeReferences[id] then
		scopeReferences[id] = scopeReferences[id] - n;
	else
		scopeReferences[id] = 0;
	end
	if not b then
		self.parentScope:removeReferenceToHigherScope(scope, id, n);
	end
end

-- Rename Variables from that scope downwards
-- this function needs a settings object with the following properties
-- Keywords => forbidden Variable Names
-- generateName(id, scope, originalName) => function to generate unique variable name based on the id and scope
function Scope:renameVariables(settings)
	if(not self.isGlobal) then
		local prefix = settings.prefix or "";
		local forbiddenNamesLookup = {};
		for _, keyword in pairs(settings.Keywords) do
			forbiddenNamesLookup[keyword] = true;
		end

		for scope, ids in pairs(self.variablesFromHigherScopes) do
			for id, count in pairs(ids) do
				if count and count > 0 then
					local name = scope:getVariableName(id);
					forbiddenNamesLookup[name] = true;
				end
			end
		end

		self.variablesLookup = {};

		local i = 0;
		for id, originalName in pairs(self.variables) do
			if(not self.skipIdLookup[id] and (self.referenceCounts[id] or 0) >= 0) then
				local name;
				repeat
					name = prefix .. settings.generateName(i, self, originalName);
					if name == nil then
						name = originalName;
					end
					i = i + 1;
				until not forbiddenNamesLookup[name];

				self.variables[id] = name;
				self.variablesLookup[name] = id;
			end
		end
	end

	for _, scope in pairs(self.children) do
		scope:renameVariables(settings);
	end
end

return Scope;]==]
FILES["prometheus.unparser"] = [==[-- This Script is Part of the Prometheus Obfuscator by levno-710
--
-- unparser.lua
-- Overview:
-- This Script provides a class for lua code generation from an ast
-- This UnParser is Capable of generating LuaU and Lua5.1
--
-- Note that a LuaU ast can only be unparsed as LuaU if it contains any continue statements
--
-- Settings Object:
-- luaVersion : The LuaVersion of the Script

local config = require("config");
local Ast = require("prometheus.ast");
local Enums = require("prometheus.enums");
local util = require("prometheus.util");
local logger = require("logger");

local lookupify = util.lookupify;
local LuaVersion = Enums.LuaVersion;
local AstKind = Ast.AstKind;

local Unparser = {}

Unparser.SPACE = config.SPACE;
Unparser.TAB = config.TAB;

local function escapeString(str)
        str = util.escape(str)
        return str;
end

function Unparser:new(settings)
        local luaVersion = settings.LuaVersion or LuaVersion.LuaU;
        local conventions = Enums.Conventions[luaVersion];
        local unparser = {
                luaVersion = luaVersion;
                conventions = conventions;
                identCharsLookup = lookupify(conventions.IdentChars);
                numberCharsLookup = lookupify(conventions.NumberChars);
                prettyPrint = settings and settings.PrettyPrint or false;
                notIdentPattern = "[^" .. table.concat(conventions.IdentChars, "") .. "]";
                numberPattern = "^[" .. table.concat(conventions.NumberChars, "") .. "]";
                highlight = settings and settings.Highlight or false;
                keywordsLookup = lookupify(conventions.Keywords);
        }

        setmetatable(unparser, self);
        self.__index = self;

        return unparser;
end

function Unparser:isValidIdentifier(source)
        if(string.find(source, self.notIdentPattern)) then
                return false;
        end
        if(string.find(source, self.numberPattern)) then
                return false;
        end
        if self.keywordsLookup[source] then
                return false;
        end
        return #source > 0;
end

function Unparser:setPrettyPrint(prettyPrint)
        self.prettyPrint = prettyPrint;
end

function Unparser:getPrettyPrint()
        return self.prettyPrint;
end

function Unparser:tabs(i, ws_needed)
        return self.prettyPrint and string.rep(self.TAB, i) or ws_needed and self.SPACE or "";
end

function Unparser:newline(ws_needed)
        return self.prettyPrint and "\n" or ws_needed and self.SPACE or "";
end

function Unparser:whitespaceIfNeeded(following, ws)
        if(self.prettyPrint or self.identCharsLookup[string.sub(following, 1, 1)]) then
                return ws or self.SPACE;
        end
        return "";
end

function Unparser:whitespaceIfNeeded2(leading, ws)
        if(self.prettyPrint or self.identCharsLookup[string.sub(leading, #leading, #leading)]) then
                return ws or self.SPACE;
        end
        return "";
end

function Unparser:optionalWhitespace(ws)
        return self.prettyPrint and (ws or self.SPACE) or "";
end

function Unparser:whitespace(ws)
        return self.SPACE or ws;
end

function Unparser:unparse(ast)
        if(ast.kind ~= AstKind.TopNode) then
                logger:error("Unparser:unparse expects a TopNode as first argument")
        end

        return self:unparseBlock(ast.body);
end

-- Helper to join parts table (optimized string building)
local function joinParts(parts)
        return table.concat(parts)
end

function Unparser:unparseBlock(block, tabbing)
        if(#block.statements < 1) then
                return self:whitespace();
        end

        local parts = {}

        for i, statement in ipairs(block.statements) do
                if(statement.kind ~= AstKind.NopStatement) then
                        local statementCode = self:unparseStatement(statement, tabbing);
                        if(not self.prettyPrint and #parts > 0 and string.sub(statementCode, 1, 1) == "(") then
                                -- This is so that the following works:
                                -- print("Test");(function() print("Test2") end)();
                                statementCode = ";" .. statementCode;
                        end
                        local ws = self:whitespaceIfNeeded2(#parts > 0 and parts[#parts] or "", self:whitespaceIfNeeded(statementCode, self:newline(true)));
                        if i ~= 1 then
                                parts[#parts + 1] = ws;
                        end
                        if(self.prettyPrint) then
                                statementCode = statementCode .. ";"
                        end
                        parts[#parts + 1] = statementCode;
                end
        end

        return joinParts(parts);
end

function Unparser:unparseStatement(statement, tabbing)
        tabbing = tabbing and tabbing + 1 or 0;
        local parts = {};
        local function push(...) -- Helper to add multiple strings efficiently
                for i = 1, select('#', ...) do
                        parts[#parts + 1] = select(i, ...)
                end
        end

        if(statement.kind == AstKind.ContinueStatement) then
                push("continue");

        -- Break Statement
        elseif(statement.kind == AstKind.BreakStatement) then
                push("break");

        -- Do Statement
        elseif(statement.kind == AstKind.DoStatement) then
                local bodyCode = self:unparseBlock(statement.body, tabbing);
                push("do", self:whitespaceIfNeeded(bodyCode, self:newline(true)),
                        bodyCode, self:newline(false),
                        self:whitespaceIfNeeded2(bodyCode, self:tabs(tabbing, true)), "end");

        -- While Statement
        elseif(statement.kind == AstKind.WhileStatement) then
                local expressionCode = self:unparseExpression(statement.condition, tabbing);
                local bodyCode = self:unparseBlock(statement.body, tabbing);
                push("while", self:whitespaceIfNeeded(expressionCode), expressionCode, self:whitespaceIfNeeded2(expressionCode),
                        "do", self:whitespaceIfNeeded(bodyCode, self:newline(true)),
                        bodyCode, self:newline(false),
                        self:whitespaceIfNeeded2(bodyCode, self:tabs(tabbing, true)), "end");

        -- Repeat Until Statement
        elseif(statement.kind == AstKind.RepeatStatement) then
                local expressionCode = self:unparseExpression(statement.condition, tabbing);
                local bodyCode = self:unparseBlock(statement.body, tabbing);
                push("repeat", self:whitespaceIfNeeded(bodyCode, self:newline(true)),
                        bodyCode,
                        self:whitespaceIfNeeded2(bodyCode, self:newline() .. self:tabs(tabbing, true)), "until",
                        self:whitespaceIfNeeded(expressionCode), expressionCode);

        -- For Statement
        elseif(statement.kind == AstKind.ForStatement) then
                local bodyCode = self:unparseBlock(statement.body, tabbing);
                push("for", self:whitespace(), statement.scope:getVariableName(statement.id), self:optionalWhitespace(), "=");
                push(self:optionalWhitespace(), self:unparseExpression(statement.initialValue, tabbing), ",");
                push(self:optionalWhitespace(), self:unparseExpression(statement.finalValue, tabbing), ",");
                local incrementByCode = statement.incrementBy and self:unparseExpression(statement.incrementBy, tabbing) or "1";
                push(self:optionalWhitespace(), incrementByCode, self:whitespaceIfNeeded2(incrementByCode), "do",
                        self:whitespaceIfNeeded(bodyCode, self:newline(true)),
                        bodyCode, self:newline(false),
                        self:whitespaceIfNeeded2(bodyCode, self:tabs(tabbing, true)), "end");

        -- For In Statement
        elseif(statement.kind == AstKind.ForInStatement) then
                push("for", self:whitespace());
                for i, id in ipairs(statement.ids) do
                        if(i ~= 1) then
                                push(",", self:optionalWhitespace());
                        end
                        push(statement.scope:getVariableName(id));
                end
                push(self:whitespace(), "in");
                local exprcode = self:unparseExpression(statement.expressions[1], tabbing);
                push(self:whitespaceIfNeeded(exprcode), exprcode);
                for i = 2, #statement.expressions, 1 do
                        exprcode = self:unparseExpression(statement.expressions[i], tabbing);
                        push(",", self:optionalWhitespace(), exprcode);
                end
                local bodyCode = self:unparseBlock(statement.body, tabbing);
                push(self:whitespaceIfNeeded2(#parts > 0 and parts[#parts] or ""), "do", self:whitespaceIfNeeded(bodyCode, self:newline(true)),
                        bodyCode, self:newline(false),
                        self:whitespaceIfNeeded2(bodyCode, self:tabs(tabbing, true)), "end");

        -- If Statement
        elseif(statement.kind == AstKind.IfStatement) then
                local exprcode = self:unparseExpression(statement.condition, tabbing);
                local bodyCode = self:unparseBlock(statement.body, tabbing);
                push("if", self:whitespaceIfNeeded(exprcode), exprcode, self:whitespaceIfNeeded2(exprcode), "then",
                        self:whitespaceIfNeeded(bodyCode, self:newline(true)), bodyCode);

                for i, eif in ipairs(statement.elseifs) do
                        exprcode = self:unparseExpression(eif.condition, tabbing);
                        bodyCode = self:unparseBlock(eif.body, tabbing);
                        local lastPart = #parts > 0 and parts[#parts] or "";
                        push(self:newline(false), self:whitespaceIfNeeded2(lastPart, self:tabs(tabbing, true)),
                                "elseif", self:whitespaceIfNeeded(exprcode), exprcode, self:whitespaceIfNeeded2(exprcode),
                                "then", self:whitespaceIfNeeded(bodyCode, self:newline(true)), bodyCode);
                end

                if(statement.elsebody) then
                        bodyCode = self:unparseBlock(statement.elsebody, tabbing);
                        local lastPart = #parts > 0 and parts[#parts] or "";
                        push(self:newline(false), self:whitespaceIfNeeded2(lastPart, self:tabs(tabbing, true)),
                                "else", self:whitespaceIfNeeded(bodyCode, self:newline(true)), bodyCode);
                end

                push(self:newline(false), self:whitespaceIfNeeded2(bodyCode, self:tabs(tabbing, true)), "end");

        -- Function Declaration
        elseif(statement.kind == AstKind.FunctionDeclaration) then
                local funcname = statement.scope:getVariableName(statement.id);
                for _, index in ipairs(statement.indices) do
                        funcname = funcname .. "." .. index;
                end
                push("function", self:whitespace(), funcname, "(");
                for i, arg in ipairs(statement.args) do
                        if i > 1 then
                                push(",", self:optionalWhitespace());
                        end
                        if(arg.kind == AstKind.VarargExpression) then
                                push("...");
                        else
                                push(arg.scope:getVariableName(arg.id));
                        end
                end
                push(")");
                local bodyCode = self:unparseBlock(statement.body, tabbing);
                push(self:newline(false), bodyCode, self:newline(false),
                        self:whitespaceIfNeeded2(bodyCode, self:tabs(tabbing, true)), "end");

        -- Local Function Declaration
        elseif(statement.kind == AstKind.LocalFunctionDeclaration) then
                local funcname = statement.scope:getVariableName(statement.id);
                push("local", self:whitespace(), "function", self:whitespace(), funcname, "(");
                for i, arg in ipairs(statement.args) do
                        if i > 1 then
                                push(",", self:optionalWhitespace());
                        end
                        if(arg.kind == AstKind.VarargExpression) then
                                push("...");
                        else
                                push(arg.scope:getVariableName(arg.id));
                        end
                end
                push(")");
                local bodyCode = self:unparseBlock(statement.body, tabbing);
                push(self:newline(false), bodyCode, self:newline(false),
                        self:whitespaceIfNeeded2(bodyCode, self:tabs(tabbing, true)), "end");

        -- Local Variable Declaration
        elseif(statement.kind == AstKind.LocalVariableDeclaration) then
                push("local", self:whitespace());
                for i, id in ipairs(statement.ids) do
                        if i > 1 then
                                push(",", self:optionalWhitespace());
                        end
                        push(statement.scope:getVariableName(id));
                end
                if(#statement.expressions > 0) then
                        push(self:optionalWhitespace(), "=", self:optionalWhitespace());
                        for i, expr in ipairs(statement.expressions) do
                                if i > 1 then
                                        push(",", self:optionalWhitespace());
                                end
                                push(self:unparseExpression(expr, tabbing + 1));
                        end
                end

        -- Function Call Statement
        elseif(statement.kind == AstKind.FunctionCallStatement) then
                if not (statement.base.kind == AstKind.IndexExpression or statement.base.kind == AstKind.VariableExpression) then
                        push("(", self:unparseExpression(statement.base, tabbing), ")");
                else
                        push(self:unparseExpression(statement.base, tabbing));
                end
                push("(");
                for i, arg in ipairs(statement.args) do
                        if i > 1 then
                                push(",", self:optionalWhitespace());
                        end
                        push(self:unparseExpression(arg, tabbing));
                end
                push(")");

        -- Pass Self Function Call Statement
        elseif(statement.kind == AstKind.PassSelfFunctionCallStatement) then
                if not (statement.base.kind == AstKind.IndexExpression or statement.base.kind == AstKind.VariableExpression) then
                        push("(", self:unparseExpression(statement.base, tabbing), ")");
                else
                        push(self:unparseExpression(statement.base, tabbing));
                end
                push(":", statement.passSelfFunctionName, "(");
                for i, arg in ipairs(statement.args) do
                        if i > 1 then
                                push(",", self:optionalWhitespace());
                        end
                        push(self:unparseExpression(arg, tabbing));
                end
                push(")");

        elseif(statement.kind == AstKind.AssignmentStatement) then
                for i, primary_expr in ipairs(statement.lhs) do
                        if i > 1 then
                                push(",", self:optionalWhitespace());
                        end
                        push(self:unparseExpression(primary_expr, tabbing));
                end
                push(self:optionalWhitespace(), "=", self:optionalWhitespace());
                for i, expr in ipairs(statement.rhs) do
                        if i > 1 then
                                push(",", self:optionalWhitespace());
                        end
                        push(self:unparseExpression(expr, tabbing + 1));
                end

        -- Return Statement
        elseif(statement.kind == AstKind.ReturnStatement) then
                push("return");
                if(#statement.args > 0) then
                        local exprcode = self:unparseExpression(statement.args[1], tabbing);
                        push(self:whitespaceIfNeeded(exprcode), exprcode);
                        for i = 2, #statement.args, 1 do
                                exprcode = self:unparseExpression(statement.args[i], tabbing);
                                push(",", self:optionalWhitespace(), exprcode);
                        end
                end

        elseif self.luaVersion == LuaVersion.LuaU then
                local compoundOperators = {
                        [AstKind.CompoundAddStatement] = "+=",
                        [AstKind.CompoundSubStatement] = "-=",
                        [AstKind.CompoundMulStatement] = "*=",
                        [AstKind.CompoundDivStatement] = "/=",
                        [AstKind.CompoundModStatement] = "%=",
                        [AstKind.CompoundPowStatement] = "^=",
                        [AstKind.CompoundConcatStatement] = "..=",
                }

                local operator = compoundOperators[statement.kind]
                if operator then
                        push(self:unparseExpression(statement.lhs, tabbing), self:optionalWhitespace(), operator,
                                self:optionalWhitespace(), self:unparseExpression(statement.rhs, tabbing));
                else
                        logger:error(string.format("\"%s\" is not a valid unparseable statement in %s!", statement.kind, self.luaVersion))
                end
        end

        return self:tabs(tabbing, false) .. joinParts(parts);
end

function Unparser:unparseExpression(expression, tabbing)
        if expression.isParenthesizedExpression then
                local unwrapped = {}
                for k, v in pairs(expression) do
                        unwrapped[k] = v
                end
                unwrapped.isParenthesizedExpression = nil
                return "(" .. self:unparseExpression(unwrapped, tabbing) .. ")"
        end

        local parts = {};
        local function push(...)
                for i = 1, select('#', ...) do
                        parts[#parts + 1] = select(i, ...)
                end
        end

        if(expression.kind == AstKind.BooleanExpression) then
                return expression.value and "true" or "false";
        end

        if(expression.kind == AstKind.NumberExpression) then
                -- %.14g = format angka Lua 5.1 (tostring) agar output identik
                -- di Lua 5.3/5.4 (yang menampilkan float sebagai "3.0")
                local str = string.format("%.14g", expression.value);
                if(str == "inf") then
                        return "2e1024"
                end
                if(str == "-inf") then
                        return "-2e1024"
                end
                if(str:sub(1, 2) == "0.") then
                        str = str:sub(2);
                end
                return str;
        end

        if(expression.kind == AstKind.VariableExpression or expression.kind == AstKind.AssignmentVariable) then
                return expression.scope:getVariableName(expression.id);
        end

        if(expression.kind == AstKind.StringExpression) then
                return "\"" .. escapeString(expression.value) .. "\"";
        end

        if(expression.kind == AstKind.NilExpression) then
                return "nil";
        end

        if(expression.kind == AstKind.VarargExpression) then
                return "...";
        end

        local k = AstKind.OrExpression;
        if(expression.kind == k) then
                local lhs = self:unparseExpression(expression.lhs, tabbing);
                local rhs = self:unparseExpression(expression.rhs, tabbing);
                return lhs .. self:whitespaceIfNeeded2(lhs) .. "or" .. self:whitespaceIfNeeded(rhs) .. rhs;
        end

        k = AstKind.AndExpression;
        if(expression.kind == k) then
                local lhs = self:unparseExpression(expression.lhs, tabbing);
                if(Ast.astKindExpressionToNumber(expression.lhs.kind) >= Ast.astKindExpressionToNumber(k)) then
                        lhs = "(" .. lhs .. ")";
                end

                local rhs = self:unparseExpression(expression.rhs, tabbing);
                if(Ast.astKindExpressionToNumber(expression.rhs.kind) >= Ast.astKindExpressionToNumber(k)) then
                        rhs = "(" .. rhs .. ")";
                end

                return lhs .. self:whitespaceIfNeeded2(lhs) .. "and" .. self:whitespaceIfNeeded(rhs) .. rhs;
        end

        local comparisonOps = {
                [AstKind.LessThanExpression] = "<",
                [AstKind.GreaterThanExpression] = ">",
                [AstKind.LessThanOrEqualsExpression] = "<=",
                [AstKind.GreaterThanOrEqualsExpression] = ">=",
                [AstKind.NotEqualsExpression] = "~=",
                [AstKind.EqualsExpression] = "==",
        }

        local op = comparisonOps[expression.kind]
        if op then
                k = expression.kind
                local lhs = self:unparseExpression(expression.lhs, tabbing);
                if(Ast.astKindExpressionToNumber(expression.lhs.kind) >= Ast.astKindExpressionToNumber(k)) then
                        lhs = "(" .. lhs .. ")";
                end

                local rhs = self:unparseExpression(expression.rhs, tabbing);
                if(Ast.astKindExpressionToNumber(expression.rhs.kind) >= Ast.astKindExpressionToNumber(k)) then
                        rhs = "(" .. rhs .. ")";
                end

                return lhs .. self:optionalWhitespace() .. op .. self:optionalWhitespace() .. rhs;
        end

        k = AstKind.StrCatExpression
        if expression.kind == k then
                local lhs = self:unparseExpression(expression.lhs, tabbing)
                if Ast.astKindExpressionToNumber(expression.lhs.kind) >= Ast.astKindExpressionToNumber(k) then
                        lhs = "(" .. lhs .. ")"
                end

                local rhs = self:unparseExpression(expression.rhs, tabbing)
                if Ast.astKindExpressionToNumber(expression.rhs.kind) >= Ast.astKindExpressionToNumber(k) then
                        rhs = "(" .. rhs .. ")"
                end

                if self.numberCharsLookup[string.sub(lhs, #lhs, #lhs)] then
                        lhs = lhs .. " "
                end

                return lhs .. self:optionalWhitespace() .. (tostring(rhs):sub(1, 1) == "." and ".. " or "..") .. self:optionalWhitespace() .. rhs
        end

        local arithmeticOps = {
                [AstKind.AddExpression] = "+",
                [AstKind.SubExpression] = "-",
                [AstKind.MulExpression] = "*",
                [AstKind.DivExpression] = "/",
                [AstKind.ModExpression] = "%",
                [AstKind.PowExpression] = "^",
        }

        op = arithmeticOps[expression.kind]
        if op then
                k = expression.kind
                local lhs = self:unparseExpression(expression.lhs, tabbing);
                if(Ast.astKindExpressionToNumber(expression.lhs.kind) >= Ast.astKindExpressionToNumber(k)) then
                        lhs = "(" .. lhs .. ")";
                end

                local rhs = self:unparseExpression(expression.rhs, tabbing);
                if(Ast.astKindExpressionToNumber(expression.rhs.kind) >= Ast.astKindExpressionToNumber(k)) then
                        rhs = "(" .. rhs .. ")";
                end

                if op == "-" and string.sub(rhs, 1, 1) == "-" then
                        rhs = "(" .. rhs .. ")";
                end

                return lhs .. self:optionalWhitespace() .. op .. self:optionalWhitespace() .. rhs;
        end

        -- Unary Expressions
        k = AstKind.NotExpression;
        if(expression.kind == k) then
                local rhs = self:unparseExpression(expression.rhs, tabbing);
                if(Ast.astKindExpressionToNumber(expression.rhs.kind) >= Ast.astKindExpressionToNumber(k)) then
                        rhs = "(" .. rhs .. ")";
                end

                return "not" .. self:whitespaceIfNeeded(rhs) .. rhs;
        end

        k = AstKind.NegateExpression;
        if(expression.kind == k) then
                local rhs = self:unparseExpression(expression.rhs, tabbing);
                if(Ast.astKindExpressionToNumber(expression.rhs.kind) >= Ast.astKindExpressionToNumber(k)) then
                        rhs = "(" .. rhs .. ")";
                end

                if string.sub(rhs, 1, 1) == "-" then
                        rhs = "(" .. rhs .. ")";
                end

                return "-" .. rhs;
        end

        k = AstKind.LenExpression;
        if(expression.kind == k) then
                local rhs = self:unparseExpression(expression.rhs, tabbing);
                if(Ast.astKindExpressionToNumber(expression.rhs.kind) >= Ast.astKindExpressionToNumber(k)) then
                        rhs = "(" .. rhs .. ")";
                end

                return "#" .. rhs;
        end

        k = AstKind.IndexExpression;
        if(expression.kind == k or expression.kind == AstKind.AssignmentIndexing) then
                local base = self:unparseExpression(expression.base, tabbing);
                if(expression.base.kind == AstKind.VarargExpression or Ast.astKindExpressionToNumber(expression.base.kind) > Ast.astKindExpressionToNumber(k) or expression.base.kind == AstKind.StringExpression or expression.base.kind == AstKind.NumberExpression or expression.base.kind == AstKind.NilExpression) then
                        base = "(" .. base .. ")";
                end

                -- Identifier Indexing e.g: x.y instead of x["y"];
                if(expression.index.kind == AstKind.StringExpression and self:isValidIdentifier(expression.index.value)) then
                        return base .. "." .. expression.index.value;
                end

                -- Index never needs parens
                local index = self:unparseExpression(expression.index, tabbing);
                return base .. "[" .. index .. "]";
        end

        k = AstKind.FunctionCallExpression;
        if(expression.kind == k) then
                if not (expression.base.kind == AstKind.IndexExpression or expression.base.kind == AstKind.VariableExpression) then
                        push("(", self:unparseExpression(expression.base, tabbing), ")");
                else
                        push(self:unparseExpression(expression.base, tabbing));
                end
                push("(");
                for i, arg in ipairs(expression.args) do
                        if i > 1 then
                                push(",", self:optionalWhitespace());
                        end
                        push(self:unparseExpression(arg, tabbing));
                end
                push(")");
                return joinParts(parts);
        end

        k = AstKind.PassSelfFunctionCallExpression;
        if(expression.kind == k) then
                if not (expression.base.kind == AstKind.IndexExpression or expression.base.kind == AstKind.VariableExpression) then
                        push("(", self:unparseExpression(expression.base, tabbing), ")");
                else
                        push(self:unparseExpression(expression.base, tabbing));
                end
                push(":", expression.passSelfFunctionName, "(");
                for i, arg in ipairs(expression.args) do
                        if i > 1 then
                                push(",", self:optionalWhitespace());
                        end
                        push(self:unparseExpression(arg, tabbing));
                end
                push(")");
                return joinParts(parts);
        end

        k = AstKind.FunctionLiteralExpression;
        if(expression.kind == k) then
                push("function", "(");
                for i, arg in ipairs(expression.args) do
                        if i > 1 then
                                push(",", self:optionalWhitespace());
                        end
                        if(arg.kind == AstKind.VarargExpression) then
                                push("...");
                        else
                                push(arg.scope:getVariableName(arg.id));
                        end
                end
                push(")");
                local bodyCode = self:unparseBlock(expression.body, tabbing);
                push(self:newline(false), bodyCode, self:newline(false),
                        self:whitespaceIfNeeded2(bodyCode, self:tabs(tabbing, true)), "end");
                return joinParts(parts);
        end

        k = AstKind.TableConstructorExpression;
        if(expression.kind == k) then
                if(#expression.entries == 0) then return "{}" end;

                local inlineTable = #expression.entries <= 3;
                local tableTabbing = tabbing + 1;

                push("{");
                if inlineTable then
                        push(self:optionalWhitespace());
                else
                        push(self:optionalWhitespace(self:newline() .. self:tabs(tableTabbing)));
                end

                local p = false;
                for i, entry in ipairs(expression.entries) do
                        p = true;
                        local sep = self.prettyPrint and "," or (math.random(1, 2) == 1 and "," or ";");
                        if i > 1 and not inlineTable then
                                push(sep, self:optionalWhitespace(self:newline() .. self:tabs(tableTabbing)));
                        elseif i > 1 then
                                push(sep, self:optionalWhitespace());
                        end
                        if(entry.kind == AstKind.KeyedTableEntry) then
                                if(entry.key.kind == AstKind.StringExpression and self:isValidIdentifier(entry.key.value)) then
                                        push(entry.key.value);
                                else
                                        push("[", self:unparseExpression(entry.key, tableTabbing), "]");
                                end
                                push(self:optionalWhitespace(), "=", self:optionalWhitespace(), self:unparseExpression(entry.value, tableTabbing));
                        else
                                push(self:unparseExpression(entry.value, tableTabbing));
                        end
                end

                if inlineTable then
                        return joinParts(parts) .. self:optionalWhitespace() .. "}";
                end

                return joinParts(parts) .. self:optionalWhitespace((p and "," or "") .. self:newline() .. self:tabs(tabbing)) .. "}";
        end

        if (self.luaVersion == LuaVersion.LuaU) then
                k = AstKind.IfElseExpression
                if(expression.kind == k) then
                        push("if ");
                        push(self:unparseExpression(expression.condition));
                        push(" then ");
                        push(self:unparseExpression(expression.true_value));
                        for _, elseifexp in pairs(expression.elseifs) do
                                push(" elseif ");
                                push(self:unparseExpression(elseifexp.condition));
                                push(" then ");
                                push(self:unparseExpression(elseifexp.value));
                        end
                        push(" else ");
                        push(self:unparseExpression(expression.false_value));
                        return joinParts(parts);
                end
        end

        logger:error(string.format("\"%s\" is not a valid unparseable expression", expression.kind));
end

return Unparser
]==]
FILES["prometheus.ast"] = [==[-- This Script is Part of the Prometheus Obfuscator by levno-710
--
-- ast.lua
--
-- This Script provides the Abstract Syntax Tree (AST) for Prometheus.

local Ast = {}

local AstKind = {
	-- Misc
	TopNode = "TopNode";
	Block = "Block";

	-- Statements
	ContinueStatement = "ContinueStatement";
	BreakStatement = "BreakStatement";
	DoStatement = "DoStatement";
	WhileStatement = "WhileStatement";
	ReturnStatement = "ReturnStatement";
	RepeatStatement = "RepeatStatement";
	ForInStatement = "ForInStatement";
	ForStatement = "ForStatement";
	IfStatement = "IfStatement";
	FunctionDeclaration = "FunctionDeclaration";
	LocalFunctionDeclaration = "LocalFunctionDeclaration";
	LocalVariableDeclaration = "LocalVariableDeclaration";
	FunctionCallStatement = "FunctionCallStatement";
	PassSelfFunctionCallStatement = "PassSelfFunctionCallStatement";
	AssignmentStatement = "AssignmentStatement";

	-- LuaU Compound Statements
	CompoundAddStatement = "CompoundAddStatement";
	CompoundSubStatement = "CompoundSubStatement";
	CompoundMulStatement = "CompoundMulStatement";
	CompoundDivStatement = "CompoundDivStatement";
	CompoundModStatement = "CompoundModStatement";
	CompoundPowStatement = "CompoundPowStatement";
	CompoundConcatStatement = "CompoundConcatStatement";

	-- Assignment Index
	AssignmentIndexing = "AssignmentIndexing";
	AssignmentVariable = "AssignmentVariable";

	-- Expression Nodes
	BooleanExpression = "BooleanExpression";
	NumberExpression = "NumberExpression";
	StringExpression = "StringExpression";
	NilExpression = "NilExpression";
	VarargExpression = "VarargExpression";
	OrExpression = "OrExpression";
	AndExpression = "AndExpression";
	LessThanExpression = "LessThanExpression";
	GreaterThanExpression = "GreaterThanExpression";
	LessThanOrEqualsExpression = "LessThanOrEqualsExpression";
	GreaterThanOrEqualsExpression = "GreaterThanOrEqualsExpression";
	NotEqualsExpression = "NotEqualsExpression";
	EqualsExpression = "EqualsExpression";
	StrCatExpression = "StrCatExpression";
	AddExpression = "AddExpression";
	SubExpression = "SubExpression";
	MulExpression = "MulExpression";
	DivExpression = "DivExpression";
	ModExpression = "ModExpression";
	NotExpression = "NotExpression";
	LenExpression = "LenExpression";
	NegateExpression = "NegateExpression";
	PowExpression = "PowExpression";
	IndexExpression = "IndexExpression";
	FunctionCallExpression = "FunctionCallExpression";
	PassSelfFunctionCallExpression = "PassSelfFunctionCallExpression";
	VariableExpression = "VariableExpression";
	FunctionLiteralExpression = "FunctionLiteralExpression";
	TableConstructorExpression = "TableConstructorExpression";

	-- Table Entry
	TableEntry = "TableEntry";
	KeyedTableEntry = "KeyedTableEntry";

	-- Misc
	NopStatement = "NopStatement";

	IfElseExpression = "IfElseExpression";
}

local astKindExpressionLookup = {
	[AstKind.BooleanExpression] = 0;
	[AstKind.NumberExpression] = 0;
	[AstKind.StringExpression] = 0;
	[AstKind.NilExpression] = 0;
	[AstKind.VarargExpression] = 0;
	[AstKind.OrExpression] = 12;
	[AstKind.AndExpression] = 11;
	[AstKind.LessThanExpression] = 10;
	[AstKind.GreaterThanExpression] = 10;
	[AstKind.LessThanOrEqualsExpression] = 10;
	[AstKind.GreaterThanOrEqualsExpression] = 10;
	[AstKind.NotEqualsExpression] = 10;
	[AstKind.EqualsExpression] = 10;
	[AstKind.StrCatExpression] = 9;
	[AstKind.AddExpression] = 8;
	[AstKind.SubExpression] = 8;
	[AstKind.MulExpression] = 7;
	[AstKind.DivExpression] = 7;
	[AstKind.ModExpression] = 7;
	[AstKind.NotExpression] = 5;
	[AstKind.LenExpression] = 5;
	[AstKind.NegateExpression] = 5;
	[AstKind.PowExpression] = 4;
	[AstKind.IndexExpression] = 1;
	[AstKind.AssignmentIndexing] = 1;
	[AstKind.FunctionCallExpression] = 2;
	[AstKind.PassSelfFunctionCallExpression] = 2;
	[AstKind.VariableExpression] = 0;
	[AstKind.AssignmentVariable] = 0;
	[AstKind.FunctionLiteralExpression] = 3;
	[AstKind.TableConstructorExpression] = 3;
}

Ast.AstKind = AstKind;

function Ast.astKindExpressionToNumber(kind)
	return astKindExpressionLookup[kind] or 100;
end

function Ast.ConstantNode(val)
	if type(val) == "nil" then
		return Ast.NilExpression();
	end

	if type(val) == "string" then
		return Ast.StringExpression(val);
	end

	if type(val) == "number" then
		return Ast.NumberExpression(val);
	end

	if type(val) == "boolean" then
		return Ast.BooleanExpression(val);
	end
end



function Ast.NopStatement()
	return {
		kind = AstKind.NopStatement;
	}
end

function Ast.IfElseExpression(condition, true_value, elseifs, false_value)
	return {
		kind = AstKind.IfElseExpression,
		condition = condition,
		true_value = true_value,
		elseifs = elseifs,
		false_value = false_value
	}
end

-- Create Ast Top Node
function Ast.TopNode(body, globalScope)
	return {
		kind = AstKind.TopNode,
		body = body,
		globalScope = globalScope,

	}
end

function Ast.TableEntry(value)
	return {
		kind = AstKind.TableEntry,
		value = value,

	}
end

function Ast.KeyedTableEntry(key, value)
	return {
		kind = AstKind.KeyedTableEntry,
		key = key,
		value = value,

	}
end

function Ast.TableConstructorExpression(entries)
	return {
		kind = AstKind.TableConstructorExpression,
		entries = entries,
	};
end

-- Create Statement Block
function Ast.Block(statements, scope)
	return {
		kind = AstKind.Block,
		statements = statements,
		scope = scope,
	}
end

-- Create Break Statement
function Ast.BreakStatement(loop, scope)
	return {
		kind = AstKind.BreakStatement,
		loop = loop,
		scope = scope,
	}
end

-- Create Continue Statement
function Ast.ContinueStatement(loop, scope)
	return {
		kind = AstKind.ContinueStatement,
		loop = loop,
		scope = scope,
	}
end

function Ast.PassSelfFunctionCallStatement(base, passSelfFunctionName, args)
	return {
		kind = AstKind.PassSelfFunctionCallStatement,
		base = base,
		passSelfFunctionName = passSelfFunctionName,
		args = args,
	}
end

function Ast.AssignmentStatement(lhs, rhs)
	if(#lhs < 1) then
		print(debug.traceback());
		error("Something went wrong!");
	end
	return {
		kind = AstKind.AssignmentStatement,
		lhs = lhs,
		rhs = rhs,
	}
end

function Ast.CompoundAddStatement(lhs, rhs)
	return {
		kind = AstKind.CompoundAddStatement,
		lhs = lhs,
		rhs = rhs,
	}
end

function Ast.CompoundSubStatement(lhs, rhs)
	return {
		kind = AstKind.CompoundSubStatement,
		lhs = lhs,
		rhs = rhs,
	}
end

function Ast.CompoundMulStatement(lhs, rhs)
	return {
		kind = AstKind.CompoundMulStatement,
		lhs = lhs,
		rhs = rhs,
	}
end

function Ast.CompoundDivStatement(lhs, rhs)
	return {
		kind = AstKind.CompoundDivStatement,
		lhs = lhs,
		rhs = rhs,
	}
end

function Ast.CompoundPowStatement(lhs, rhs)
	return {
		kind = AstKind.CompoundPowStatement,
		lhs = lhs,
		rhs = rhs,
	}
end

function Ast.CompoundModStatement(lhs, rhs)
	return {
		kind = AstKind.CompoundModStatement,
		lhs = lhs,
		rhs = rhs,
	}
end

function Ast.CompoundConcatStatement(lhs, rhs)
	return {
		kind = AstKind.CompoundConcatStatement,
		lhs = lhs,
		rhs = rhs,
	}
end

function Ast.FunctionCallStatement(base, args)
	return {
		kind = AstKind.FunctionCallStatement,
		base = base,
		args = args,
	}
end

function Ast.ReturnStatement(args)
	return {
		kind = AstKind.ReturnStatement,
		args = args,
	}
end

function Ast.DoStatement(body)
	return {
		kind = AstKind.DoStatement,
		body = body,
	}
end

function Ast.WhileStatement(body, condition, parentScope)
	return {
		kind = AstKind.WhileStatement,
		body = body,
		condition = condition,
		parentScope = parentScope,
	}
end

function Ast.ForInStatement(scope, vars, expressions, body, parentScope)
	return {
		kind = AstKind.ForInStatement,
		scope = scope,
		ids = vars,
		vars = vars,
		expressions = expressions,
		body = body,
		parentScope = parentScope,
	}
end

function Ast.ForStatement(scope, id, initialValue, finalValue, incrementBy, body, parentScope)
	return {
		kind = AstKind.ForStatement,
		scope = scope,
		id = id,
		initialValue = initialValue,
		finalValue = finalValue,
		incrementBy = incrementBy,
		body = body,
		parentScope = parentScope,
	}
end

function Ast.RepeatStatement(condition, body, parentScope)
	return {
		kind = AstKind.RepeatStatement,
		body = body,
		condition = condition,
		parentScope = parentScope,
	}
end

function Ast.IfStatement(condition, body, elseifs, elsebody)
	return {
		kind = AstKind.IfStatement,
		condition = condition,
		body = body,
		elseifs = elseifs,
		elsebody = elsebody,
	}
end

function Ast.FunctionDeclaration(scope, id, indices, args, body)
	return {
		kind = AstKind.FunctionDeclaration,
		scope = scope,
		baseScope = scope,
		id = id,
		baseId = id,
		indices = indices,
		args = args,
		body = body,
		getName = function(self)
			return self.scope:getVariableName(self.id);
		end,
	}
end

function Ast.LocalFunctionDeclaration(scope, id, args, body)
	return {
		kind = AstKind.LocalFunctionDeclaration,
		scope = scope,
		id = id,
		args = args,
		body = body,
		getName = function(self)
			return self.scope:getVariableName(self.id);
		end,
	}
end

function Ast.LocalVariableDeclaration(scope, ids, expressions)
	return {
		kind = AstKind.LocalVariableDeclaration,
		scope = scope,
		ids = ids,
		expressions = expressions,
	}
end

function Ast.VarargExpression()
	return {
		kind = AstKind.VarargExpression;
		isConstant = false,
	}
end

function Ast.BooleanExpression(value)
	return {
		kind = AstKind.BooleanExpression,
		isConstant = true,
		value = value,
	}
end

function Ast.NilExpression()
	return {
		kind = AstKind.NilExpression,
		isConstant = true,
		value = nil,
	}
end

function Ast.NumberExpression(value)
	return {
		kind = AstKind.NumberExpression,
		isConstant = true,
		value = value,
	}
end

function Ast.StringExpression(value)
	return {
		kind = AstKind.StringExpression,
		isConstant = true,
		value = value,
	}
end

function Ast.OrExpression(lhs, rhs, simplify)
	if(simplify and rhs.isConstant and lhs.isConstant) then
		local success, val = pcall(function() return lhs.value or rhs.value end);
		if success then
			return Ast.ConstantNode(val);
		end
	end

	return {
		kind = AstKind.OrExpression,
		lhs = lhs,
		rhs = rhs,
		isConstant = false,
	}
end

function Ast.AndExpression(lhs, rhs, simplify)
	if(simplify and rhs.isConstant and lhs.isConstant) then
		local success, val = pcall(function() return lhs.value and rhs.value end);
		if success then
			return Ast.ConstantNode(val);
		end
	end

	return {
		kind = AstKind.AndExpression,
		lhs = lhs,
		rhs = rhs,
		isConstant = false,
	}
end

function Ast.LessThanExpression(lhs, rhs, simplify)
	if(simplify and rhs.isConstant and lhs.isConstant) then
		local success, val = pcall(function() return lhs.value < rhs.value end);
		if success then
			return Ast.ConstantNode(val);
		end
	end

	return {
		kind = AstKind.LessThanExpression,
		lhs = lhs,
		rhs = rhs,
		isConstant = false,
	}
end

function Ast.GreaterThanExpression(lhs, rhs, simplify)
	if(simplify and rhs.isConstant and lhs.isConstant) then
		local success, val = pcall(function() return lhs.value > rhs.value end);
		if success then
			return Ast.ConstantNode(val);
		end
	end

	return {
		kind = AstKind.GreaterThanExpression,
		lhs = lhs,
		rhs = rhs,
		isConstant = false,
	}
end

function Ast.LessThanOrEqualsExpression(lhs, rhs, simplify)
	if(simplify and rhs.isConstant and lhs.isConstant) then
		local success, val = pcall(function() return lhs.value <= rhs.value end);
		if success then
			return Ast.ConstantNode(val);
		end
	end

	return {
		kind = AstKind.LessThanOrEqualsExpression,
		lhs = lhs,
		rhs = rhs,
		isConstant = false,
	}
end

function Ast.GreaterThanOrEqualsExpression(lhs, rhs, simplify)
	if(simplify and rhs.isConstant and lhs.isConstant) then
		local success, val = pcall(function() return lhs.value >= rhs.value end);
		if success then
			return Ast.ConstantNode(val);
		end
	end

	return {
		kind = AstKind.GreaterThanOrEqualsExpression,
		lhs = lhs,
		rhs = rhs,
		isConstant = false,
	}
end

function Ast.NotEqualsExpression(lhs, rhs, simplify)
	if(simplify and rhs.isConstant and lhs.isConstant) then
		local success, val = pcall(function() return lhs.value ~= rhs.value end);
		if success then
			return Ast.ConstantNode(val);
		end
	end

	return {
		kind = AstKind.NotEqualsExpression,
		lhs = lhs,
		rhs = rhs,
		isConstant = false,
	}
end

function Ast.EqualsExpression(lhs, rhs, simplify)
	if(simplify and rhs.isConstant and lhs.isConstant) then
		local success, val = pcall(function() return lhs.value == rhs.value end);
		if success then
			return Ast.ConstantNode(val);
		end
	end

	return {
		kind = AstKind.EqualsExpression,
		lhs = lhs,
		rhs = rhs,
		isConstant = false,
	}
end

function Ast.StrCatExpression(lhs, rhs, simplify)
	if(simplify and rhs.isConstant and lhs.isConstant) then
		local success, val = pcall(function() return lhs.value .. rhs.value end);
		if success then
			return Ast.ConstantNode(val);
		end
	end

	return {
		kind = AstKind.StrCatExpression,
		lhs = lhs,
		rhs = rhs,
		isConstant = false,
	}
end

function Ast.AddExpression(lhs, rhs, simplify)
	if(simplify and rhs.isConstant and lhs.isConstant) then
		local success, val = pcall(function() return lhs.value + rhs.value end);
		if success then
			return Ast.ConstantNode(val);
		end
	end

	return {
		kind = AstKind.AddExpression,
		lhs = lhs,
		rhs = rhs,
		isConstant = false,
	}
end

function Ast.SubExpression(lhs, rhs, simplify)
	if(simplify and rhs.isConstant and lhs.isConstant) then
		local success, val = pcall(function() return lhs.value - rhs.value end);
		if success then
			return Ast.ConstantNode(val);
		end
	end

	return {
		kind = AstKind.SubExpression,
		lhs = lhs,
		rhs = rhs,
		isConstant = false,
	}
end

function Ast.MulExpression(lhs, rhs, simplify)
	if(simplify and rhs.isConstant and lhs.isConstant) then
		local success, val = pcall(function() return lhs.value * rhs.value end);
		if success then
			return Ast.ConstantNode(val);
		end
	end

	return {
		kind = AstKind.MulExpression,
		lhs = lhs,
		rhs = rhs,
		isConstant = false,
	}
end

function Ast.DivExpression(lhs, rhs, simplify)
	if(simplify and rhs.isConstant and lhs.isConstant and rhs.value ~= 0) then
		local success, val = pcall(function() return lhs.value / rhs.value end);
		if success then
			return Ast.ConstantNode(val);
		end
	end

	return {
		kind = AstKind.DivExpression,
		lhs = lhs,
		rhs = rhs,
		isConstant = false,
	}
end

function Ast.ModExpression(lhs, rhs, simplify)
	if(simplify and rhs.isConstant and lhs.isConstant) then
		local success, val = pcall(function() return lhs.value % rhs.value end);
		if success then
			return Ast.ConstantNode(val);
		end
	end

	return {
		kind = AstKind.ModExpression,
		lhs = lhs,
		rhs = rhs,
		isConstant = false,
	}
end

function Ast.NotExpression(rhs, simplify)
	if(simplify and rhs.isConstant) then
		local success, val = pcall(function() return not rhs.value end);
		if success then
			return Ast.ConstantNode(val);
		end
	end

	return {
		kind = AstKind.NotExpression,
		rhs = rhs,
		isConstant = false,
	}
end

function Ast.NegateExpression(rhs, simplify)
	if(simplify and rhs.isConstant) then
		local success, val = pcall(function() return -rhs.value end);
		if success then
			return Ast.ConstantNode(val);
		end
	end

	return {
		kind = AstKind.NegateExpression,
		rhs = rhs,
		isConstant = false,
	}
end

function Ast.LenExpression(rhs, simplify)
	if(simplify and rhs.isConstant) then
		local success, val = pcall(function() return #rhs.value end);
		if success then
			return Ast.ConstantNode(val);
		end
	end

	return {
		kind = AstKind.LenExpression,
		rhs = rhs,
		isConstant = false,
	}
end

function Ast.PowExpression(lhs, rhs, simplify)
	if(simplify and rhs.isConstant and lhs.isConstant) then
		local success, val = pcall(function() return lhs.value ^ rhs.value end);
		if success then
			return Ast.ConstantNode(val);
		end
	end

	return {
		kind = AstKind.PowExpression,
		lhs = lhs,
		rhs = rhs,
		isConstant = false,
	}
end

function Ast.IndexExpression(base, index)
	return {
		kind = AstKind.IndexExpression,
		base = base,
		index = index,
		isConstant = false,
	}
end

function Ast.AssignmentIndexing(base, index)
	return {
		kind = AstKind.AssignmentIndexing,
		base = base,
		index = index,
		isConstant = false,
	}
end

function Ast.PassSelfFunctionCallExpression(base, passSelfFunctionName, args)
	return {
		kind = AstKind.PassSelfFunctionCallExpression,
		base = base,
		passSelfFunctionName = passSelfFunctionName,
		args = args,

	}
end

function Ast.FunctionCallExpression(base, args)
	return {
		kind = AstKind.FunctionCallExpression,
		base = base,
		args = args,
	}
end

function Ast.VariableExpression(scope, id)
	scope:addReference(id);
	return {
		kind = AstKind.VariableExpression,
		scope = scope,
		id = id,
		getName = function(self)
			return self.scope.getVariableName(self.id);
		end,
	}
end

function Ast.AssignmentVariable(scope, id)
	scope:addReference(id);
	return {
		kind = AstKind.AssignmentVariable,
		scope = scope,
		id = id,
		getName = function(self)
			return self.scope.getVariableName(self.id);
		end,
	}
end

function Ast.FunctionLiteralExpression(args, body)
	return {
		kind = AstKind.FunctionLiteralExpression,
		args = args,
		body = body,
	}
end



return Ast;
]==]
FILES["prometheus.util"] = [==[-- This Script is Part of the Prometheus Obfuscator by levno-710
--
-- util.lua
--
-- This Script provides some utility functions for Prometheus.

local function lookupify(tb)
	local tb2 = {};
	for _, v in ipairs(tb) do
		tb2[v] = true
	end
	return tb2
end

local function unlookupify(tb)
	local tb2 = {};
	for v, _ in pairs(tb) do
		table.insert(tb2, v);
	end
	return tb2;
end

local function escape(str)
	return str:gsub(".", function(char)
		local byte = string.byte(char)
		if byte >= 32 and byte <= 126 and char ~= "\\" and char ~= "\"" and char ~= "\'" then
			return char
		end
		if(char == "\\") then
			return "\\\\";
		end
		if(char == "\n") then
			return "\\n";
		end
		if(char == "\r") then
			return "\\r";
		end
		if(char == "\"") then
			return "\\\"";
		end
		if(char == "\'") then
			return "\\\'";
		end
		return string.format("\\%03d", byte);
	end)
end

local function chararray(str)
	local tb = {};
	for i = 1, str:len(), 1 do
		table.insert(tb, str:sub(i, i));
	end
	return tb;
end

local function keys(tb)
	local keyset = {}
	local n=0
	for k, _ in pairs(tb) do
		n = n + 1
		keyset[n] = k
	end
	return keyset
end

local utf8char;
do
	local string_char = string.char
	function utf8char(cp)
	  if cp < 128 then
		return string_char(cp)
	  end
	  local suffix = cp % 64
	  local c4 = 128 + suffix
	  cp = (cp - suffix) / 64
	  if cp < 32 then
		return string_char(192 + cp, c4)
	  end
	  suffix = cp % 64
	  local c3 = 128 + suffix
	  cp = (cp - suffix) / 64
	  if cp < 16 then
		return string_char(224 + cp, c3, c4)
	  end
	  suffix = cp % 64
	  cp = (cp - suffix) / 64
	  return string_char(240 + cp, 128 + suffix, c3, c4)
	end
  end

local function shuffle(tb)
	for i = #tb, 2, -1 do
		local j = math.random(i)
		tb[i], tb[j] = tb[j], tb[i]
	end
	return tb
end

local function readonly(obj)
	local r = newproxy(true);
	getmetatable(r).__index = obj;
	return r;
end

return {
	lookupify = lookupify,
	unlookupify = unlookupify,
	escape = escape,
	chararray = chararray,
	keys = keys,
	shuffle = shuffle,
	utf8char = utf8char,
	readonly = readonly
}
]==]
FILES["logger"] = [==[-- This Script is Part of the Prometheus Obfuscator by levno-710
--
-- logger.lua
--
-- This Script provides a Logger for Prometheus.

local logger = {}
local config = require("config");
local colors = require("colors");

logger.LogLevel = {
	Error = 0,
	Warn = 1,
	Log = 2,
	Info = 2,
	Debug = 3,
}

logger.logLevel = logger.LogLevel.Log;

logger.debugCallback = function(...)
	print(colors(config.NameUpper .. ": " ..  ..., "grey"));
end;
function logger:debug(...)
	if self.logLevel >= self.LogLevel.Debug then
		self.debugCallback(...);
	end
end

logger.logCallback = function(...)
	print(colors(config.NameUpper .. ": ", "magenta") .. ...);
end;
function logger:log(...)
	if self.logLevel >= self.LogLevel.Log then
		self.logCallback(...);
	end
end

function logger:info(...)
	if self.logLevel >= self.LogLevel.Log then
		self.logCallback(...);
	end
end

logger.warnCallback = function(...)
	print(colors(config.NameUpper .. ": " .. ..., "yellow"));
end;
function logger:warn(...)
	if self.logLevel >= self.LogLevel.Warn then
		self.warnCallback(...);
	end
end

logger.errorCallback = function(...)
	print(colors(config.NameUpper .. ": " .. ..., "red"))
	error(...);
end;
function logger:error(...)
	self.errorCallback(...);
	error(config.NameUpper .. ": logger.errorCallback did not throw an Error!");
end


return logger;]==]
FILES["colors"] = [==[-- This Script is Part of the Prometheus Obfuscator by levno-710
--
-- colors.lua
--
-- This Script provides a simple method for syntax highlighting of Lua code

local keys = {
	reset = 0,
	bright = 1,
	dim = 2,
	underline = 4,
	blink = 5,
	reverse = 7,
	hidden = 8,
	black = 30,
	pink = 91,
	red = 31,
	green = 32,
	yellow = 33,
	blue = 34,
	magenta = 35,
	cyan = 36,
	grey = 37,
	gray = 37,
	white = 97,
	blackbg = 40,
	redbg = 41,
	greenbg = 42,
	yellowbg = 43,
	bluebg = 44,
	magentabg = 45,
	cyanbg = 46,
	greybg = 47,
	graybg = 47,
	whitebg = 107,
}

local escapeString = string.char(27) .. "[%dm"
local function escapeNumber(number)
	return escapeString:format(number)
end

local settings = {
	enabled = true,
}

local function colors(str, ...)
	if not settings.enabled then
		return str
	end
	str = tostring(str or "")

	local escapes = {}
	for _, name in ipairs({ ... }) do
		table.insert(escapes, escapeNumber(keys[name]))
	end

	return escapeNumber(keys.reset) .. table.concat(escapes) .. str .. escapeNumber(keys.reset)
end

return setmetatable(settings, {
	__call = function(_, ...)
		return colors(...)
	end,
})
]==]
FILES["config"] = [==[-- This Script is Part of the Prometheus Obfuscator by Levno_710
--
-- config.lua
--
-- In this Script, some Global config Variables are defined

local NAME = "Prometheus";
local REVISION = "Alpha";
local VERSION = "v0.2";
local BY = "levno-710";

for _, currArg in pairs(arg) do
	if currArg == "--CI" then
		local releaseName = string.gsub(string.format("%s %s %s", NAME, REVISION, VERSION), "%s", "-")
		print(releaseName)
	end

	if currArg == "--FullVersion" then
		print(VERSION)
	end
end

-- Config Starts here
return {
	Name = NAME,
	NameUpper = string.upper(NAME),
	NameAndVersion = string.format("%s %s", NAME, VERSION),
	Version = VERSION;
	Revision = REVISION;
	-- Config Starts Here
	IdentPrefix = "__prometheus_"; -- The Prefix used for Identifiers generated by PROMETHEUS. NOTE: There should be no identifiers in the script to be obfuscated starting with that prefix, because that can lead to weird bugs

	SPACE = " "; -- The Whitespace to be used by the unparser
	TAB = "\t"; -- The Tab Whitespace to be used by the unparser for pretty printing
}]==]
FILES["passes.runoracle"] = [==[-- ============================================================================
-- pass: runoracle -- dekripsi string multi-lapis lewat eksekusi runtime
--
-- Setelah lapis-1 string didekripsi (pass encstrings), sering tersisa rantai
-- kedua: proxy[<string intermediate>] yang petaannya dibuat decoder LAYER
-- DALAM saat runtime. Pass ini:
--   1. menjalankan hasil angkatan di sandbox (env mock MoonLoader/umum,
--      batas instruksi) dengan setmetatable dipasang hook
--   2. merekam semua tabel __index yang dipakai proxy STRINGS -> pemetaan
--      kunci(string intermediate) -> nilai(plaintext)
--   3. mengganti node proxy[kunci] di AST dengan literal plaintext
--
-- Defensif: kegagalan eksekusi/sandbox hanya mengurangi cakupan, tidak
-- merusak output.
-- ============================================================================

local Ast = require("prometheus.ast")
local visitast = require("prometheus.visitast")
local AstKind = Ast.AstKind

local function varKey(node)
    return tostring(node.scope) .. ":" .. tostring(node.id)
end

local function isVarExp(node)
    return node ~= nil
        and (node.kind == AstKind.VariableExpression
             or node.kind == AstKind.AssignmentVariable)
end

local function readKey(node)
    if node == nil then return nil end
    local k = node.kind
    if k == AstKind.VariableExpression
        or k == AstKind.AssignmentVariable then
        return varKey(node)
    end
    if k == AstKind.IndexExpression and isVarExp(node.base)
       and node.index and node.index.kind == AstKind.NumberExpression then
        return "idx:" .. tostring(node.base and node.base.scope) .. ":"
            .. tostring(node.base and node.base.id)
            .. ":" .. tostring(math.floor(node.index.value))
    end
    return nil
end

-- ------------------------------------------------- sandbox oracle eksekusi --
local function runOracle(ctx, src)
    local captured = {}   -- daftar tabel __index yang terekam
    local records = {}    -- argumen fungsi API yang terekam (utk laporan)
    local seenLookup = {} -- hasil akses __index-fungsi (kunci -> nilai)
    local mockMemo = {}

    local function magicMock(name)
        if mockMemo[name] then return mockMemo[name] end
        local t
        t = setmetatable({
            __mockname = name,
        }, {
            __index = function(tt, k)
                if k == "__mockname" then return name end
                local sub = magicMock(name .. "." .. tostring(k))
                return sub
            end,
            __call = function(self, ...)
                local args = { ... }
                records[#records + 1] = { api = name, args = args }
                -- kembalikan mock lain agar rantai API tetap hidup
                return magicMock(name .. "()"), magicMock(name .. "()2")
            end,
        })
        mockMemo[name] = t
        return t
    end

    local hookedMt = setmetatable({}, {
        __index = function(_, k) return nil end,
        __newindex = function() end,
        __metatable = "locked",
    })

    local env = {}
    -- stdlib
    for _, name in ipairs({ "ipairs", "pairs", "next", "type", "tonumber",
        "tostring", "pcall", "xpcall", "select", "setmetatable",
        "getmetatable", "rawget", "rawset", "rawequal", "unpack",
        "loadstring", "load", "getfenv", "setfenv", "newproxy",
        "assert", "error" }) do
        if type(_G[name]) ~= "function" and _VERSION ~= "Lua 5.1" then
            -- di 5.2+ beberapa tak ada; biarkan nil
        end
        env[name] = _G[name]
    end
    if not env.newproxy then
        env.newproxy = function(u) return setmetatable({}, {}) end
    end
    if not env.getfenv then
        env.getfenv = nil -- ekspresi `getfenv and getfenv() or _ENV` jatuh ke _ENV
    end
    env.table = table
    env.string = string
    env.math = math
    env.os = { time = function() return 1000000 end, clock = os and os.clock or function() return 0 end }
    env._ENV = env
    env._G = env
    env.arg = {}

    -- setmetatable ternoda:
    --  * __index tabel  -> simpan tabelnya (isi terkumpul setelah jalan)
    --  * __index fungsi -> bungkus: rekam (kunci -> hasil) setiap akses
    env.setmetatable = function(t, mt)
        if type(mt) == "table" then
            local ix = mt.__index
            if type(ix) == "table" then
                captured[#captured + 1] = ix
            elseif type(ix) == "function" then
                local orig = ix
                mt.__index = function(tt, k)
                    local v = orig(tt, k)
                    if type(k) == "string" and type(v) == "string" then
                        seenLookup[k] = v
                    end
                    return v
                end
            end
        end
        return setmetatable(t, mt)
    end
    env.getmetatable = function(t)
        -- beberapa kode cek __metatable; kembalikan asli
        return getmetatable(t)
    end

    -- mock API skrip (MoonLoader style + umum)
    local function recFn(name)
        return function(...)
            local args = { ... }
            records[#records + 1] = { api = name, args = args }
            return magicMock(name)
        end
    end
    env.script_name = recFn("script_name")
    env.script_author = recFn("script_author")
    env.script_version = recFn("script_version")
    env.sampRegisterChatCommand = recFn("sampRegisterChatCommand")
    env.sampAddChatMessage = recFn("sampAddChatMessage")
    env.sampSetChatInputEnabled = recFn("sampSetChatInputEnabled")
    env.sampSetChatInputDisabled = recFn("sampSetChatInputDisabled")
    env.isSampAvailable = function() return true end
    env.isSampfuncsLoaded = function() return true end
    env.isKeyDown = function() return false end
    env.isKeyPressed = function() return false end
    env.setCharAnimSpeed = recFn("setCharAnimSpeed")
    env.setCharCoordinates = recFn("setCharCoordinates")
    env.PLAYER_PED = 1
    env.PLAYER_HANDLE = 1
    env.print = function() end
    local waitN = 0
    env.wait = function(t)
        waitN = waitN + 1
        if waitN > 60 then error("ORACLE-STOP", 0) end
    end

    -- require: imgui mock dgn callback yg dipanggil agar string frame terdekripsi
    env.require = function(name)
        if type(name) == "string" and name:match("imgui") then
            local imgui = {}
            imgui.new = magicMock("imgui.new")
            imgui.bool = function(v) return { [0] = v and 1 or 0 } end
            imgui.float = function(v) return { [0] = v } end
            imgui.int = function(v) return { [0] = v } end
            imgui.ImVec2 = function(a, b) return { x = a, y = b } end
            imgui.Cond = setmetatable({}, { __index = function() return 1 end })
            imgui.WindowFlags = setmetatable({}, { __index = function() return 0 end })
            imgui.OnFrame = function(f1, f2)
                -- jalankan callback frame utk memicu dekripsi string UI
                if type(f2) == "function" then
                    for _ = 1, 2 do pcall(f2) end
                end
                return recFn("OnFrame")
            end
            setmetatable(imgui, {
                __index = function(_, k)
                    return recFn("imgui." .. tostring(k))
                end,
            })
            return imgui
        end
        return magicMock("require." .. tostring(name))
    end

    -- TANPA fallback global: global yang hilang tetap nil seperti runtime
    -- asli, agar alur kode identik

    -- batas instruksi
    local limitHits = 0
    if debug and debug.sethook then
        debug.sethook(function()
            limitHits = limitHits + 1
            if limitHits > 2200 then error("ORACLE-COUNT", 0) end
        end, "", 150000)
    end

    local chunk, lerr
    if setfenv then
        chunk, lerr = (loadstring or load)(src, "=oracle")
        if chunk then setfenv(chunk, env) end
    else
        chunk, lerr = load(src, "=oracle", "t", env)
    end
    local ran, rerr = false, nil
    if chunk then
        ran, rerr = pcall(chunk)
    end
    if debug and debug.sethook then debug.sethook() end
    return captured, records, tostring(rerr or lerr or ""), ran, seenLookup
end

-- --------------------------------------------------------------- terapkan ---
local function applyOracle(ctx, ast)
    -- utamakan sumber asli: file asli dijamin berjalan sebagaimana mestinya,
    -- sehingga decoder runtime mengisi cache string seadanya
    local src = ctx.originalCode or ctx.unparse(ast, false)
    local captured, records, rerr, ran, seenLookup = runOracle(ctx, src)

    -- gabungkan pemetaan kunci -> nilai (string -> string)
    local map = {}
    local nMap = 0
    local function textScore(x)
        local good = 0
        for i = 1, #x do
            local b = string.byte(x, i)
            if (b >= 32 and b <= 126) or b == 10 then
                good = good + 1
            end
        end
        return good / #x
    end
    local function addMap(k, v)
        if type(k) == "number" then
            k = tostring(math.floor(k))
        end
        if type(k) ~= "string" or type(v) ~= "string" or #v == 0 then
            return
        end
        if map[k] == nil then
            map[k] = v
            nMap = nMap + 1
        elseif map[k] ~= v and textScore(v) > textScore(map[k]) then
            map[k] = v
        end
    end
    for _, tab in ipairs(captured) do
        local nk, nv, kinds = 0, 0, {}
        for k, v in pairs(tab) do
            addMap(k, v)
        end
        for k, v in pairs(tab) do
            addMap(k, v)
        end
    end
    for k, v in pairs(seenLookup) do
        addMap(k, v)
    end

    ctx.log(string.format(
        "oracle: %d proxy terekam, %d entri pemetaan, berjalan=%s (%s)",
        #captured, nMap, tostring(ran), rerr:sub(1, 120)))
    ctx.oracleMap = map

    if nMap == 0 then return 0 end

    -- propagasi konstanta ringan per blok + penggantian
    local replaced = 0
    local function processBlock(block)
        local env = {}
        for _, st in ipairs(block.statements) do
            if st.kind == AstKind.AssignmentStatement
               or st.kind == AstKind.LocalVariableDeclaration then
                local lhss, rhss
                if st.kind == AstKind.AssignmentStatement then
                    lhss, rhss = st.lhs, st.rhs
                else
                    lhss = st.ids
                    rhss = st.expressions or {}
                end
                -- kandidat: index dengan kunci string konstanta
                for i = 1, #lhss do
                    local r = rhss[i]
                    if r and r.kind == AstKind.IndexExpression then
                        local iv = r.index
                        local key
                        if iv and iv.kind == AstKind.StringExpression then
                            key = iv.value
                        elseif iv and iv.kind == AstKind.NumberExpression then
                            key = tostring(iv.value)
                        elseif iv then
                            local rk = readKey(iv)
                            if rk and env[rk] then
                                local cv = env[rk]
                                if cv.t == "str" then
                                    key = cv.v
                                elseif cv.t == "num" then
                                    key = tostring(cv.v)
                                end
                            end
                        end
                        if key and map[key] then
                            r.__oracle_replacement =
                                Ast.StringExpression(map[key])
                        end
                    end
                end
                -- perbarui env
                for i = 1, #lhss do
                    local lhs = lhss[i]
                    local r = rhss[i]
                    local key = readKey(lhs)
                    if key then
                        if r and r.kind == AstKind.StringExpression then
                            env[key] = { t = "str", v = r.value }
                        elseif r and isVarExp(r) then
                            env[key] = env[readKey(r)]
                        else
                            env[key] = nil
                        end
                    end
                end
            elseif st.kind == AstKind.IfStatement then
                local branches = { st.body }
                for _, e in ipairs(st.elseifs or {}) do
                    table.insert(branches, e.body)
                end
                if st.elsebody then table.insert(branches, st.elsebody) end
                for _, br in ipairs(branches) do
                    processBlock(br)
                end
            elseif st.kind == AstKind.DoStatement then
                processBlock(st.body)
            elseif st.kind == AstKind.WhileStatement
                or st.kind == AstKind.RepeatStatement then
                processBlock(st.body)
            end
        end
    end

    visitast(ast, function(node)
        if node.kind == AstKind.Block then
            pcall(processBlock, node)
        end
        return nil
    end, nil)

    visitast(ast, nil, function(node)
        if node.__oracle_replacement then
            local r = node.__oracle_replacement
            node.__oracle_replacement = nil
            ctx.report.strings_decrypted = ctx.report.strings_decrypted + 1
            replaced = replaced + 1
            return r
        end
        return nil
    end)

    if replaced > 0 then
        ctx.markStep("EncryptStrings(oracle-runtime)")
    end
    return replaced
end

return {
    apply = function(ctx, ast)
        if not ctx.vmOutput then return 0 end
        local ok, n = pcall(applyOracle, ctx, ast)
        if not ok then
            ctx.warn("oracle gagal: " .. tostring(n))
            return 0
        end
        if n and n > 0 then
            ctx.log("oracle: " .. n .. " string dipulihkan dari runtime")
        end
        return n or 0
    end,
}
]==]
FILES["passes.antitamper"] = [==[-- ============================================================================
-- pass: antitamper -- membuang stub Anti-Tamper & WatermarkCheck
--
-- AntiTamper menyuntikkan satu do-block berisi:
--   local valid = '<str>'
--   for i = 0, N do ... if valid ~= ... then while true do end end ... end
--   [debug.sethook / traceback / pcall checks]  (UseDebug)
--   if valid then else <trap> end
-- Semua hanya pemeriksaan integritas -> aman dibuang seluruhnya.
--
-- WatermarkCheck menyuntikkan:
--   if _WATERMARK ~= '<content>' then return end
-- Watermark menyuntikkan: _WATERMARK = ('...'):gsub(...)
-- ============================================================================

local Ast = require("prometheus.ast")
local visitast = require("prometheus.visitast")
local AstKind = Ast.AstKind

-- skor kemiripan do-block dengan stub Anti-Tamper
local function antiTamperScore(ctx, doStat)
    local score = 0
    local emptyWhileTraps = 0
    local validVar = nil
    local validAssigns = 0
    local hasPcallChain = false
    local hasErrorTrap = false
    local hasForSanity = false

    local first = doStat.body.statements[1]
    if first and first.kind == AstKind.LocalVariableDeclaration
       and #first.ids == 1 then
        validVar = { scope = first.scope, id = first.ids[1] }
    end

    visitast(Ast.TopNode(Ast.Block({ doStat }, doStat.body.scope)), function(node)
        -- jangan turun ke dalam function literal (bukan bagian struktur utama)
        if node.kind == AstKind.WhileStatement then
            if #node.body.statements == 0 then
                emptyWhileTraps = emptyWhileTraps + 1
            end
        elseif node.kind == AstKind.ForStatement then
            -- for i = 0, N do
            if node.initialValue and node.initialValue.kind == AstKind.NumberExpression
               and node.initialValue.value == 0 then
                hasForSanity = true
            end
        elseif node.kind == AstKind.RepeatStatement then
            -- repeat ... until <valid-var>
            if node.condition.kind == AstKind.VariableExpression
               and validVar
               and node.condition.scope == validVar.scope
               and node.condition.id == validVar.id then
                hasErrorTrap = true
            end
        end
        if node.kind == AstKind.AssignmentStatement then
            for i, lhs in ipairs(node.lhs) do
                if lhs.kind == AstKind.AssignmentVariable and validVar
                   and lhs.scope == validVar.scope and lhs.id == validVar.id then
                    validAssigns = validAssigns + 1
                    local r = node.rhs[i]
                    if r and r.kind == AstKind.AndExpression then
                        hasPcallChain = true
                    end
                end
            end
        end
        return nil
    end, nil)

    if emptyWhileTraps >= 1 then score = score + 2 end
    if hasForSanity then score = score + 2 end
    if validAssigns >= 3 then score = score + 2 end
    if hasPcallChain then score = score + 1 end
    if hasErrorTrap then score = score + 2 end

    return score
end

return {
    apply = function(ctx, ast)
        local root = ast.body
        local removed = 0

        -- 1) AntiTamper do-block
        local out = {}
        for _, st in ipairs(root.statements) do
            if st.kind == AstKind.DoStatement then
                local score = antiTamperScore(ctx, st)
                if score >= 5 then
                    removed = removed + 1
                    ctx.report.antitamper_removed = true
                    -- statement ini dibuang (tidak dimasukkan ke out)
                else
                    table.insert(out, st)
                end
            else
                table.insert(out, st)
            end
        end
        root.statements = out

        -- 2) WatermarkCheck: if _VAR ~= "..." then return end
        local out2 = {}
        for _, st in ipairs(root.statements) do
            local drop = false
            if st.kind == AstKind.IfStatement and #st.elseifs == 0 and not st.elsebody then
                if st.condition.kind == AstKind.NotEqualsExpression
                   and st.condition.rhs.kind == AstKind.StringExpression
                   and st.condition.lhs.kind == AstKind.VariableExpression
                   and st.condition.lhs.scope.isGlobal
                   and #st.body.statements == 1
                   and st.body.statements[1].kind == AstKind.ReturnStatement
                   and #st.body.statements[1].args == 0 then
                    drop = true
                end
            end
            if drop then
                removed = removed + 1
            else
                table.insert(out2, st)
            end
        end
        root.statements = out2

        -- 3) Watermark: _VAR = ("..."):gsub(...)
        local out3 = {}
        for _, st in ipairs(root.statements) do
            local drop = false
            if st.kind == AstKind.PassSelfFunctionCallStatement
               and st.func ~= nil -- expr :gsub(...)
               then
                -- bentuk: ("konten"):gsub(".+", function(s) _VAR = s end)
                if st.base and st.base.kind == AstKind.StringExpression then
                    drop = true
                end
            end
            if drop then
                removed = removed + 1
            else
                table.insert(out3, st)
            end
        end
        root.statements = out3

        if removed > 0 then ctx.markStep("Anti-Tamper/Watermark") end
        return removed
    end,
}
]==]
FILES["passes.encstrings"] = [==[-- ============================================================================
-- pass: encstrings -- membalikkan EncryptStrings
--
-- Prometheus mengenkripsi setiap string menjadi:
--   STRINGS[ DECRYPT("<blob terenkripsi>", <seed>) ]
-- dan menyuntikkan blok dekripsi (PRNG + charmap) di awal script.
--
-- Mode 1 (script biasa / pasca-unwrap): blok injeksi masih utuh -> blok
--         dijalankan di sandbox, lalu tiap pemakaian dievaluasi.
-- Mode 2 (pasca-devirtualisasi VM): blok injeksi sudah dipecah menjadi
--         statement register VM. Kunci PRNG diekstrak dari pola
--         `(state * M + A) % 2^45`, `(state * K) % 257`, dan literal
--         prevVal, lalu dekripsi dihitung ulang di sini.
-- ============================================================================

local Ast = require("prometheus.ast")
local visitast = require("prometheus.visitast")
local AstKind = Ast.AstKind

local C45  = 35184372088832
local C257 = 257
local C256 = 256
local C255 = 255

-- --------------------------------------------------------------- dekripsi ---
-- replika persis algoritma DECRYPT hasil injeksi EncryptStrings
local function makeDecryptor(M, A, K, secret8)
    local state45, state8 = 0, 2
    local buf = {}
    local function nextByte()
        if #buf == 0 then
            state45 = (state45 * M + A) % C45
            repeat state8 = state8 * K % C257 until state8 ~= 1
            local r = state8 % 32
            local shift = 13 - (state8 - r) / 32
            local n = math.floor(state45 / 2 ^ shift) % 4294967296 / 2 ^ r
            local rnd = math.floor(n % 1 * 4294967296) + math.floor(n)
            local low16 = rnd % 65536
            local high16 = (rnd - low16) / 65536
            buf = {
                low16 % 256,
                (low16 - low16 % 256) / 256,
                high16 % 256,
                (high16 - high16 % 256) / 256,
            }
        end
        return table.remove(buf) -- konsumsi dari belakang (b4 dulu)
    end
    return function(str, seed)
        state45 = seed % C45
        state8 = seed % C255 + 2
        buf = {}
        local prevVal = secret8
        local out = {}
        for i = 1, #str do
            prevVal = (string.byte(str, i) + nextByte() + prevVal) % C256
            out[i] = string.char(prevVal)
        end
        return table.concat(out)
    end
end

-- ------------------------------------------------------------- util AST ----
local function hasIdScope(node)
    return node ~= nil and node.id ~= nil and node.scope ~= nil
end

local function constOf(node)
    if node.kind == AstKind.NumberExpression
        or node.kind == AstKind.StringExpression
        or node.kind == AstKind.BooleanExpression then
        return node.value
    end
    return nil
end

-- cari pasangan (scope,id) variabel root yang dirujuk dari dalam do-block
local function findOuterRefs(ctx, doStat, rootScope)
    local seen, list = {}, {}
    visitast(Ast.TopNode(Ast.Block({ doStat }, rootScope)), function(node)
        if hasIdScope(node) and node.scope == rootScope then
            local key = node.id
            if not seen[key] then
                seen[key] = true
                table.insert(list, { scope = node.scope, id = node.id })
            end
        end
        return nil
    end, nil)
    return list
end

local function varKey(scope, id) return tostring(scope) .. ":" .. id end

-- scan seluruh assignment: kembalikan daftar {stmt, i, targetScope, targetId, rhs}
local function iterAssignTargets(ctx, ast)
    local out = {}
    visitast(ast, function(node)
        if node.kind == AstKind.Block then
            for _, st in ipairs(node.statements) do
                if st.kind == AstKind.AssignmentStatement then
                    for i = 1, #st.lhs do
                        local lhs = st.lhs[i]
                        if lhs.kind == AstKind.AssignmentVariable then
                            table.insert(out, {
                                stmt = st, i = i, scope = lhs.scope, id = lhs.id,
                                rhs = st.rhs[i],
                            })
                        end
                    end
                elseif st.kind == AstKind.LocalVariableDeclaration then
                    for i = 1, #st.ids do
                        table.insert(out, {
                            stmt = st, i = i, scope = st.scope, id = st.ids[i],
                            rhs = st.expressions[i] or (Ast.NilExpression()),
                            isLocalDecl = true,
                        })
                    end
                end
            end
        end
        return nil
    end, nil)
    return out
end

-- ============================================================== MODE 1 ====
local function applySourceMode(ctx, ast)
    local root = ast.body
    local count = 0

    -- cari kandidat do-block injektor: merujuk tepat 2 variabel root scope
    local injector
    for _, st in ipairs(root.statements) do
        if st.kind == AstKind.DoStatement then
            local refs = findOuterRefs(ctx, st, root.scope)
            if #refs == 2 then
                -- harus ada assignment setmetatable & definisi fungsi di dalamnya
                local hasSM, hasFn, hasC45 = false, false, false
                visitast(Ast.TopNode(Ast.Block({ st }, root.scope)), function(node)
                    if node.kind == AstKind.FunctionDeclaration then
                        hasFn = true
                    end
                    if node.kind == AstKind.AssignmentStatement then
                        for _, e in ipairs(node.rhs) do
                            if e.kind == AstKind.FunctionCallExpression then hasSM = true end
                            if e.kind == AstKind.FunctionLiteralExpression then hasFn = true end
                        end
                    end
                    if node.kind == AstKind.NumberExpression and node.value == C45 then
                        hasC45 = true
                    end
                    return nil
                end, nil)
                if hasSM and hasFn and hasC45 then
                    injector = st
                    injector.__deobf_refs = refs
                    break
                end
            end
        end
    end
    if not injector then return 0 end
    -- identifikasi X (fungsi DECRYPT) dan Y (tabel STRINGS)
    local xVar, yVar
    visitast(Ast.TopNode(Ast.Block({ injector }, root.scope)), function(node)
        if node.kind == AstKind.FunctionDeclaration and node.scope == root.scope then
            xVar = { scope = node.scope, id = node.id }
        elseif node.kind == AstKind.AssignmentStatement then
            for i = 1, #node.lhs do
                local lhs = node.lhs[i]
                if lhs.kind == AstKind.AssignmentVariable and lhs.scope == root.scope then
                    local r = node.rhs[i]
                    if r and r.kind == AstKind.FunctionLiteralExpression then
                        xVar = { scope = lhs.scope, id = lhs.id }
                    elseif r and r.kind == AstKind.FunctionCallExpression then
                        yVar = { scope = lhs.scope, id = lhs.id }
                    end
                end
            end
        end
        return nil
    end, nil)
    if not (xVar and yVar) then return 0 end

    -- kumpulkan pemakaian: Y[ X("<blob>", seed) ]
    local usages = {}
    visitast(ast, nil, function(node)
        if node.kind == AstKind.IndexExpression
           and node.base.kind == AstKind.VariableExpression
           and node.base.scope == yVar.scope and node.base.id == yVar.id
           and node.index.kind == AstKind.FunctionCallExpression
           and node.index.base.kind == AstKind.VariableExpression
           and node.index.base.scope == xVar.scope and node.index.base.id == xVar.id
           and #node.index.args == 2 then
            local blob = node.index.args[1]
            local seed = node.index.args[2]
            if blob.kind == AstKind.StringExpression and seed.kind == AstKind.NumberExpression then
                table.insert(usages, { node = node, blob = blob.value, seed = seed.value })
            end
        end
        return nil
    end)
    if #usages == 0 then return 0 end

    -- sandbox: jalankan blok injektor lalu evaluasi tiap (blob, seed)
    local xName = root.scope:getVariableName(xVar.id)
    local yName = root.scope:getVariableName(yVar.id)
    local parts = {}
    table.insert(parts, ctx.unparse(Ast.TopNode(Ast.Block({ injector }, root.scope))))
    table.insert(parts, "local __R = {}")
    for i, u in ipairs(usages) do
        table.insert(parts, string.format(
            "__R[%d] = (function() local __ok, __v = pcall(function() return %s[%s(%s, %s)] end) if __ok then return __v end return nil end)()",
            i, yName, xName,
            (Ast.StringExpression(u.blob).value and string.format("%q", u.blob) or "nil"),
            tostring(u.seed)))
    end
    table.insert(parts, "return __R")
    local chunk = table.concat(parts, "\n")

    local results, err = ctx.sandboxRun(chunk)
    local decrypted = results and results[2] or nil

    local replaced = 0
    if decrypted then
        for i, u in ipairs(usages) do
            local plain = decrypted[i]
            if type(plain) == "string" then
                u.node.__deobf_replacement = Ast.StringExpression(plain)
                replaced = replaced + 1
            end
        end
    end

    -- terapkan penggantian (post-visit: ganti IndexExpression dengan literal)
    visitast(ast, nil, function(node)
        if node.__deobf_replacement then
            local r = node.__deobf_replacement
            node.__deobf_replacement = nil
            ctx.report.strings_decrypted = ctx.report.strings_decrypted + 1
            return r
        end
        return nil
    end)

    -- buang injektor bila aman
    if replaced == #usages then
        -- cari deklarasi `local X, Y` di root
        local declStat
        for _, st in ipairs(root.statements) do
            if st.kind == AstKind.LocalVariableDeclaration and st.scope == root.scope then
                local idsSet = {}
                for _, id in ipairs(st.ids) do idsSet[id] = true end
                if idsSet[xVar.id] and idsSet[yVar.id] and #st.ids == 2 then
                    declStat = st
                end
            end
        end
        -- pastikan tidak ada referensi tersisa (di luar injektor + decl)
        local remaining = 0
        visitast(ast, function(node)
            if hasIdScope(node) and node.scope == root.scope
               and (node.id == xVar.id or node.id == yVar.id) then
                remaining = remaining + 1
            end
            return nil
        end, nil)
        local own = 0
        local ownStmts = { injector, declStat }
        for _, st in ipairs(ownStmts) do
            if st then
                visitast(Ast.TopNode(Ast.Block({ st }, root.scope)), function(node)
                    if hasIdScope(node) and node.scope == root.scope
                       and (node.id == xVar.id or node.id == yVar.id) then
                        own = own + 1
                    end
                    return nil
                end, nil)
            end
        end
        if remaining - own == 0 then
            local out = {}
            for _, st in ipairs(root.statements) do
                if st ~= injector and st ~= declStat then table.insert(out, st) end
            end
            root.statements = out
        else
            ctx.warn("EncryptStrings: injektor dibiarkan (masih ada referensi)")
        end
    else
        ctx.warn(string.format(
            "EncryptStrings: %d/%d string berhasil didekripsi -- sisanya dibiarkan",
            replaced, #usages))
    end

    ctx.markStep("EncryptStrings")
    return replaced
end

-- ============================================================== MODE 2 ====
-- pasca-devirtualisasi VM (termasuk bentuk terstruktur): konstanta berpindah
-- lewat register (R1..Rn / BT[k]) sehingga pola lama (literal langsung di
-- argumen) tidak terdeteksi. Strategi:
--   * propagasi konstanta simbolik per blok; nilai tak-diketahui membawa
--     IDENTITAS variabel agar pola PRNG yang dipecah ke beberapa statement
--     tetap dikenali: (var*M)+A % 2^45, var*K % 257, rantai %256
--   * kandidat dekripsi = pemanggilan 2-arg (string, angka besar) yang hasil
--     pemanggilannya dipakai sebagai index (proxy STRINGS)
--   * K dan secret8 boleh di-brute-force; validasi lewat ke-secerahan hasil
local function applyVMMode(ctx, ast)
    local C45, C257, C256, C255 = 35184372088832, 257, 256, 255
    -- peta dari oracle runtime: seed(angka, string desimal) -> plaintext
    local oracleMap = ctx.oracleMap or {}
    local function oraclePlain(seed)
        if type(seed) == "number" then
            return oracleMap[tostring(math.floor(seed))]
        end
        return nil
    end

    -- varKey lokal: menerima NODE (beda dgn varKey(scope,id) level file)
    local function varKey(node)
        return tostring(node.scope) .. ":" .. tostring(node.id)
    end

    -- -------------------------------------------------- nilai simbolik ----
    -- t: "str" | "num" | "call"{blob,seed} | "sym"{op,a,b} | "var"{key}
    -- kunci env untuk pembacaan register: var lokal -> "scope:id",
    -- entri tabel BT[k] -> "idx:scope:baseid:k"
    local function isVarExp(node)
        return node ~= nil
            and (node.kind == AstKind.VariableExpression
                 or node.kind == AstKind.AssignmentVariable)
    end
    local function readKey(node)
        if node == nil then return nil end
        local k = node.kind
        if k == AstKind.VariableExpression
            or k == AstKind.AssignmentVariable then
            return varKey(node)
        end
        if k == AstKind.IndexExpression
           and isVarExp(node.base)
           and node.index and node.index.kind == AstKind.NumberExpression then
            return "idx:" .. tostring(node.base and node.base.scope) .. ":"
                .. tostring(node.base and node.base.id)
                .. ":" .. tostring(math.floor(node.index.value))
        end
        return nil
    end

    local function evalExpr(node, env)
        if node == nil then return nil end
        local k = node.kind
        if k == AstKind.StringExpression then
            return { t = "str", v = node.value }
        end
        if k == AstKind.NumberExpression then
            return { t = "num", v = node.value }
        end
        if k == AstKind.VariableExpression
            or k == AstKind.AssignmentVariable then
            return env[varKey(node)] or { t = "var", key = varKey(node) }
        end
        if k == AstKind.IndexExpression then
            local key = readKey(node)
            if key then
                return env[key] or { t = "var", key = key }
            end
            return nil
        end
        if k == AstKind.FunctionCallExpression then
            local a1 = node.args[1] and evalExpr(node.args[1], env) or nil
            local a2 = node.args[2] and evalExpr(node.args[2], env) or nil
            if a1 and a2 and #node.args == 2
               and a1.t == "str" and a2.t == "num" then
                return { t = "call", blob = a1.v, seed = a2.v }
            end
            return { t = "var", key = "call:" .. tostring(node) }
        end
        if node.lhs ~= nil and node.rhs ~= nil then
            local a = evalExpr(node.lhs, env)
            local b = evalExpr(node.rhs, env)
            if a == nil or b == nil then return nil end
            local op
            if k == AstKind.MulExpression then op = "mul"
            elseif k == AstKind.AddExpression then op = "add"
            elseif k == AstKind.SubExpression then op = "sub"
            elseif k == AstKind.ModExpression then op = "mod"
            elseif k == AstKind.DivExpression then op = "div"
            elseif k == AstKind.PowExpression then op = "pow"
            else return nil end
            return { t = "sym", op = op, a = a, b = b }
        end
        return nil
    end

    local function numVal(x)
        if x and x.t == "num" then return x.v end
        return nil
    end
    local function strVal(x)
        if x and x.t == "str" then return x.v end
        return nil
    end

    -- ------------------------------------------------- ekstraksi pola -----
    local params = { M = {}, A = {}, K = {}, PV = {} }
    local function addParam(kind, v)
        if v == nil then return end
        local list = params[kind]
        for _, x in ipairs(list) do
            if x == v then return end
        end
        list[#list + 1] = v
    end

    local function collectVars(x, acc)
        if x == nil then return acc end
        if x.t == "var" then acc[x.key] = true
        elseif x.t == "sym" then
            collectVars(x.a, acc); collectVars(x.b, acc)
        end
        return acc
    end

    -- cari pasangan (konstanta, referensi-var) pada operasi biner
    local function constVarSide(x)
        -- hasil: (konstanta, varKey) bila salah satu sisi konstanta & sisi
        -- lain var
        if x == nil or x.t ~= "sym" then return nil end
        if x.op ~= "mul" and x.op ~= "add" then return nil end
        local a, b = x.a, x.b
        if a.t == "num" and b.t == "var" then
            return a.v, b.key
        end
        if b.t == "num" and a.t == "var" then
            return b.v, a.key
        end
        return nil
    end

    local function inspectSym(sym)
        if sym == nil or sym.t ~= "sym" then return end
        if sym.op == "mod" then
            local m = numVal(sym.b)
            if m == nil and sym.b.t == "sym" then
                -- mod dgn pembagi non-literal: coba nilai var dari simbol
                -- (tidak dilacak; lewati)
                m = nil
            end
            if m == C257 then
                local ck, vk = constVarSide(sym.a)
                if ck and vk then addParam("K", ck) end
            elseif m == C45 then
                local inner = sym.a
                if inner and inner.t == "sym" and inner.op == "add" then
                    -- dua sisi add: satu berisi (var*M), satu konstanta A
                    local sides = { inner.a, inner.b }
                    for si = 1, 2 do
                        local other = sides[3 - si]
                        local ck, vk = constVarSide(sides[si])
                        if ck and vk then
                            local aa = numVal(other)
                            if aa then
                                addParam("M", ck); addParam("A", aa)
                            end
                        end
                    end
                end
            elseif m == C256 then
                local vs = collectVars(sym.a, {})
                for vk in pairs(vs) do
                    addParam("PV", vk)
                end
            end
        end
        inspectSym(sym.a)
        inspectSym(sym.b)
    end

    -- ------------------------------------------------------- kumpul data --
    local candidates = {}
    local pvConsts = {}

    local function tryCandidate(indexNode, callVal, env)
        if callVal and callVal.t == "call" then
            table.insert(candidates, {
                indexNode = indexNode, blob = callVal.blob, seed = callVal.seed,
            })
        end
    end

    local function processBlock(block)
        local env = {}
        for _, st in ipairs(block.statements) do
            if st.kind == AstKind.AssignmentStatement
               or st.kind == AstKind.LocalVariableDeclaration then
                local lhss, rhss
                if st.kind == AstKind.AssignmentStatement then
                    lhss, rhss = st.lhs, st.rhs
                else
                    lhss = st.ids
                    rhss = st.expressions or {}
                end
                -- 1) kandidat: RHS berupa index dengan key = hasil call
                for i = 1, #lhss do
                    local r = rhss[i]
                    if r and r.kind == AstKind.IndexExpression then
                        local iv = r.index
                        local cv
                        if iv then
                            local rk = readKey(iv)
                            if rk then
                                cv = env[rk]
                            elseif iv.kind == AstKind.FunctionCallExpression then
                                cv = evalExpr(iv, env)
                            end
                        end
                        tryCandidate(r, cv, env)
                    end
                end
                -- 2) evaluasi RHS (nilai lama utk self-reference)
                local vals = {}
                for i = 1, #lhss do
                    local r = rhss[i]
                    vals[i] = r and evalExpr(r, env) or nil
                end
                -- 3) perbarui env + inspeksi pola
                for i = 1, #lhss do
                    local lhs = lhss[i]
                    local v = vals[i]
                    local key
                    if st.kind == AstKind.LocalVariableDeclaration then
                        -- ids berupa ANGKA (id variabel), scope dari statement
                        key = tostring(st.scope) .. ":" .. tostring(lhs)
                    elseif lhs.kind == AstKind.AssignmentVariable
                       or lhs.kind == AstKind.VariableExpression then
                        key = varKey(lhs)
                    elseif lhs.kind == AstKind.AssignmentIndexing then
                        key = readKey({
                            kind = AstKind.IndexExpression,
                            base = lhs.base,
                            index = lhs.index,
                        })
                    end
                    if key then
                        if v and v.t == "sym" then inspectSym(v) end
                        env[key] = v
                        if v and v.t == "num" then
                            pvConsts[key] = pvConsts[key] or {}
                            table.insert(pvConsts[key], v.v)
                        end
                    end
                end
            elseif st.kind == AstKind.IfStatement then
                local branches = { st.body }
                for _, e in ipairs(st.elseifs or {}) do
                    table.insert(branches, e.body)
                end
                if st.elsebody then table.insert(branches, st.elsebody) end
                for _, br in ipairs(branches) do
                    local saved = {}
                    for k2, v2 in pairs(env) do saved[k2] = v2 end
                    processBlock(br)
                    env = saved
                end
            elseif st.kind == AstKind.DoStatement then
                processBlock(st.body)
            elseif st.kind == AstKind.WhileStatement
                or st.kind == AstKind.RepeatStatement then
                processBlock(st.body)
            end
        end
    end

    local dbgErr = 0
    visitast(ast, function(node)
        if node.kind == AstKind.Block then
            local okP, errP = pcall(processBlock, node)
            if not okP and dbgErr < 4 then
                dbgErr = dbgErr + 1
            end
        end
        return nil
    end, nil)

    if #candidates == 0 then return 0 end

    -- ------------------------------------------------------- dekryptor ----
    local function makeDecryptor(M, A, K, secret8)
        local state45, state8 = 0, 2
        local buf = {}
        local function nextByte()
            if #buf == 0 then
                state45 = (state45 * M + A) % C45
                repeat state8 = state8 * K % C257 until state8 ~= 1
                local r = state8 % 32
                local shift = 13 - (state8 - r) / 32
                local n = math.floor(state45 / 2 ^ shift) % 4294967296 / 2 ^ r
                local rnd = math.floor(n % 1 * 4294967296) + math.floor(n)
                local low16 = rnd % 65536
                local high16 = (rnd - low16) / 65536
                buf = {
                    low16 % 256,
                    (low16 - low16 % 256) / 256,
                    high16 % 256,
                    (high16 - high16 % 256) / 256,
                }
            end
            return table.remove(buf)
        end
        return function(str, seed)
            state45 = seed % C45
            state8 = seed % C255 + 2
            buf = {}
            local prevVal = secret8
            local out = {}
            for i = 1, #str do
                prevVal = (string.byte(str, i) + nextByte() + prevVal) % C256
                out[i] = string.char(prevVal)
            end
            return table.concat(out)
        end
    end

    local function looksSane(s)
        if #s == 0 then return false end
        local printable = 0
        for i = 1, #s do
            local b = string.byte(s, i)
            if (b >= 32 and b <= 126) or b == 10 or b == 9 or b == 13 then
                printable = printable + 1
            end
        end
        return printable / #s >= 0.8
    end

    local function blobUsable(blob)
        if #blob < 2 then return false end
        for i = 1, #blob do
            local b = string.byte(blob, i)
            if b < 32 or b > 126 then return true end
        end
        return false
    end

    local usable = {}
    for _, c in ipairs(candidates) do
        if type(c.blob) == "string" and type(c.seed) == "number"
           and c.seed >= 100000 and blobUsable(c.blob) then
            table.insert(usable, c)
        end
    end
    if #usable == 0 then return 0 end

    -- ------------------------------------------------ kombinasi kunci -----
    local Mlist, Alist, Klist, S8list = params.M, params.A, params.K, {}
    for _, vk in ipairs(params.PV or {}) do
        for _, c in ipairs(pvConsts[vk] or {}) do
            if c >= 0 and c <= 255 then
                local dup = false
                for _, x in ipairs(S8list) do
                    if x == c then dup = true break end
                end
                if not dup then table.insert(S8list, c) end
            end
        end
    end
    if #Mlist == 0 or #Alist == 0 then
        ctx.warn("EncryptStrings(VM): pola PRNG (M,A) tidak ditemukan")
        return 0
    end
    if #Klist == 0 then
        for k = 2, 256 do table.insert(Klist, k) end
    end
    if #S8list == 0 then
        for s = 0, 255 do table.insert(S8list, s) end
    end

    -- pasangan ber-kebenaran- ground truth: kandidat yang seed-nya ada di
    -- peta oracle -> (blob, seed, plaintext) dipakai memvalidasi kunci PRNG
    local truth = {}
    local trusted = 0
    for _, c in ipairs(usable) do
        local op = oraclePlain(c.seed)
        if op then
            c.plain = op
            c.trusted = true
            trusted = trusted + 1
            truth[#truth + 1] = c
        end
    end
    -- pilih kunci PRNG: yang mereproduksi SEMUA pasangan ground truth
    local bestDecryptor, bestOk = nil, 0
    if #truth > 0 then
        for _, M in ipairs(Mlist) do
            for _, A in ipairs(Alist) do
                for _, K in ipairs(Klist) do
                    for _, S8 in ipairs(S8list) do
                        local dec = makeDecryptor(M, A, K, S8)
                        local okN = 0
                        for _, c in ipairs(truth) do
                            local okP, plain = pcall(dec, c.blob, c.seed)
                            if okP and plain == c.plain then
                                okN = okN + 1
                            end
                        end
                        if okN > bestOk then
                            bestOk = okN
                            bestDecryptor = dec
                        end
                        if okN == #truth then break end
                    end
                    if bestOk == #truth then break end
                end
                if bestOk == #truth then break end
            end
            if bestOk == #truth then break end
        end
        if bestOk < #truth then
            ctx.warn(string.format(
                "EncryptStrings(VM): kunci PRNG hanya cocok %d/%d pasangan oracle",
                bestOk, #truth))
        end
    else
        -- tanpa ground truth: pakai sanity-check lama
        local probe = {}
        for i = 1, math.min(#usable, 8) do probe[i] = usable[i] end
        for _, M in ipairs(Mlist) do
            for _, A in ipairs(Alist) do
                for _, K in ipairs(Klist) do
                    for _, S8 in ipairs(S8list) do
                        local dec = makeDecryptor(M, A, K, S8)
                        local okN = 0
                        for _, c in ipairs(probe) do
                            local okP, plain = pcall(dec, c.blob, c.seed)
                            if okP and type(plain) == "string"
                               and looksSane(plain) then
                                okN = okN + 1
                            end
                        end
                        if okN > bestOk then
                            bestOk = okN
                            bestDecryptor = dec
                        end
                        if okN == #probe then break end
                    end
                    if bestOk == #probe then break end
                end
                if bestOk == #probe then break end
            end
            if bestOk == #probe then break end
        end
        if bestOk < #probe then
            ctx.warn("EncryptStrings(VM): kunci tidak meyakinkan (tanpa oracle)")
        end
    end

    -- terapkan: trusted langsung; sisanya lewat dekriptor terpilih
    local replaced = 0
    for _, c in ipairs(usable) do
        if not c.plain and bestDecryptor then
            local okP, plain = pcall(bestDecryptor, c.blob, c.seed)
            if okP and type(plain) == "string" and looksSane(plain) then
                c.plain = plain
            end
        end
    end

    for _, c in ipairs(usable) do
        if c.plain then
            c.indexNode.__deobf_replacement = Ast.StringExpression(c.plain)
            replaced = replaced + 1
        end
    end

    visitast(ast, nil, function(node)
        if node.__deobf_replacement then
            local r = node.__deobf_replacement
            node.__deobf_replacement = nil
            ctx.report.strings_decrypted = ctx.report.strings_decrypted + 1
            return r
        end
        return nil
    end)

    if replaced == 0 then return 0 end
    ctx.markStep("EncryptStrings(VM)")
    return replaced
end

return {
    apply = function(ctx, ast)
        if ctx.vmOutput then
            return applyVMMode(ctx, ast)
        end
        return applySourceMode(ctx, ast)
    end,
}
]==]
FILES["passes.rename"] = [==[-- ============================================================================
-- pass: rename -- mengganti nama variabel hasil obfuscation menjadi terbaca
--
-- Nama lokal hasil generator Prometheus (MangledShuffled/Il/Confuse) berupa
-- karakter acak. Pass ini mengganti nama-nama lokal yang "terlihat mangled"
-- dengan urutan nama pendek (a, b, ..., a1, b1, ...).
-- Nama global TIDAK diubah (bermakna secara semantik).
-- Nama runtime hasil devirtualisasi (env, unpack, pos, args, upvals, RET,
-- UPVALS, R1, F1, dst.) juga dipertahankan.
-- ============================================================================

local Ast = require("prometheus.ast")
local Enums = require("prometheus.enums")

local function protectName(name)
    if type(name) ~= "string" then return true end
    -- nama runtime hasil devirtualisasi
    if name:match("^R%d+$") or name:match("^F%d+$") or name:match("^B%d+$")
       or name:match("^VM_?block_%d+$") then
        return true
    end
    if name:match("^%u[%u%d_]*$") and #name >= 2 then
        return true -- UPVALS, ALLOC_UPVAL, dst.
    end
    if name:match("^%l+[%l%d_]*$") and #name <= 12 then
        return true -- env, unpack, upvals, proxy, fibonacci, dst.
    end
    if name:match("^__") then return true end
    return false
end

return {
    apply = function(ctx, ast)
        local keywords = {}
        pcall(function()
            for _, kw in ipairs(Enums.Conventions[Enums.LuaVersion.Lua51].Keywords) do
                keywords[kw] = true
            end
        end)

        -- kumpulkan SEMUA nama variabel existing di seluruh file agar nama
        -- baru tidak pernah menabrak (menghindari shadowing lintas scope)
        local allNames = {}
        local function collectNames(scope)
            for _, name in pairs(scope.variables) do
                if type(name) == "string" then allNames[name] = true end
            end
            for _, child in pairs(scope.children or {}) do
                collectNames(child)
            end
        end
        collectNames(ast.globalScope)

        local letters = "abcdefghijklmnopqrstuvwxyz"
        local counter = 0
        local used = {}
        local function nextName()
            local nm
            repeat
                counter = counter + 1
                local i = counter - 1
                local base = letters:sub((i % 26) + 1, (i % 26) + 1)
                local n = math.floor(i / 26)
                nm = (n == 0) and base or (base .. (n + 1))
            until not keywords[nm] and not allNames[nm] and not used[nm]
            used[nm] = true
            return nm
        end

        local function renameScope(scope)
            if scope.isGlobal then
                -- global tidak di-rename, tapi tetap turun ke children
            else
                for id, name in pairs(scope.variables) do
                    if type(name) == "string" and not protectName(name) then
                        local newName = nextName()
                        scope.variablesLookup[name] = nil
                        scope.variables[id] = newName
                        scope.variablesLookup[newName] = id
                    end
                end
            end
            for _, child in pairs(scope.children or {}) do
                renameScope(child)
            end
        end

        renameScope(ast.globalScope)
        return counter
    end,
}
]==]
FILES["passes.proxify"] = [==[-- ============================================================================
-- pass: proxify -- membalikkan ProxifyLocals
--
-- ProxifyLocals mengubah setiap local menjadi objek proxy:
--   local X = setmetatable({[VN] = <nilai>}, {
--       [opSet] = function(s, v) s[VN] = v end,   -- setValue
--       [opGet] = function(s, v) return s[VN] end -- getValue
--   })
--   pembacaan : X  ->  (X <opGet> <noise>)   atau  X[<noise>] (opGet=__index)
--   penulisan : X = v  ->  EMPTYFN(X <opSet> v)
--   target    : X[VN] = v
--
-- Strategi:
--   1) previsit : ubah deklarasi proxy -> nilai asli; ubah pemanggilan
--      EMPTYFN(...) -> assignment; buang indeks VN pada target/function-decl
--   2) postvisit: setiap ekspresi op yang operand-nya variabel proxy mentah
--      -> ganti dengan variabel itu (hasil ditandai agar tidak diproses
--      berulang oleh level luar)
--   3) buang deklarasi alias setmetatable & fungsi kosong
-- ============================================================================

local Ast = require("prometheus.ast")
local visitast = require("prometheus.visitast")
local AstKind = Ast.AstKind

local function isVarExp(node)
    return node ~= nil and node.kind == AstKind.VariableExpression
end

-- bentuk deklarasi proxy: SETMT({[VN]=E}, {[op1]=f, [op2]=f})
-- mengembalikan VN, E, opSetConstructor, opGetConstructor atau nil
local function analyzeProxyDecl(ctx, expr, setmtVar)
    if expr == nil or expr.kind ~= AstKind.FunctionCallExpression then return nil end
    if not (expr.base.kind == AstKind.VariableExpression
        and expr.base.scope == setmtVar.scope and expr.base.id == setmtVar.id) then
        return nil
    end
    if #expr.args ~= 2 then return nil end
    local t1, t2 = expr.args[1], expr.args[2]
    if t1.kind ~= AstKind.TableConstructorExpression
       or t2.kind ~= AstKind.TableConstructorExpression then return nil end
    if #t1.entries ~= 1 then return nil end
    local e1 = t1.entries[1]
    if e1.kind ~= AstKind.KeyedTableEntry
       or e1.key.kind ~= AstKind.StringExpression then return nil end
    local VN = e1.key.value
    local value = e1.value

    local opSet, opGet
    for _, e in ipairs(t2.entries) do
        if e.kind ~= AstKind.KeyedTableEntry
           or e.key.kind ~= AstKind.StringExpression
           or e.value.kind ~= AstKind.FunctionLiteralExpression
           or #e.value.args ~= 2 then
            return nil
        end
        local fn = e.value
        local selfArg, argArg = fn.args[1], fn.args[2]
        local body = fn.body
        local isSet = #body.statements == 1
            and body.statements[1].kind == AstKind.AssignmentStatement
            and #body.statements[1].lhs == 1
            and body.statements[1].lhs[1].kind == AstKind.AssignmentIndexing
            and body.statements[1].lhs[1].index.kind == AstKind.StringExpression
            and body.statements[1].lhs[1].index.value == VN
            and body.statements[1].lhs[1].base.kind == AstKind.VariableExpression
            and body.statements[1].lhs[1].base.scope == selfArg.scope
            and body.statements[1].lhs[1].base.id == selfArg.id
        local isGet = #body.statements == 1
            and body.statements[1].kind == AstKind.ReturnStatement
            and #body.statements[1].args == 1
            and (body.statements[1].args[1].kind == AstKind.IndexExpression
                 and body.statements[1].args[1].base.kind == AstKind.VariableExpression
                 and body.statements[1].args[1].base.scope == selfArg.scope
                 and body.statements[1].args[1].base.id == selfArg.id
                 and body.statements[1].args[1].index.kind == AstKind.StringExpression
                 and body.statements[1].args[1].index.value == VN)
        -- juga bentuk rawget: return rawget(self, "VN")
        if not isGet and #body.statements == 1
           and body.statements[1].kind == AstKind.ReturnStatement
           and #body.statements[1].args == 1
           and body.statements[1].args[1].kind == AstKind.FunctionCallExpression then
            local call = body.statements[1].args[1]
            if #call.args == 2 and call.args[2].kind == AstKind.StringExpression
               and call.args[2].value == VN
               and call.args[1].kind == AstKind.VariableExpression
               and call.args[1].scope == selfArg.scope
               and call.args[1].id == selfArg.id then
                isGet = true
            end
        end
        if isSet then
            opSet = e.key.value
        elseif isGet then
            opGet = e.key.value
        end
    end

    if not (opSet and opGet) then return nil end
    -- konversi nama metamethod -> constructor AST
    local opConstructors = {
        __add     = Ast.AddExpression,
        __sub     = Ast.SubExpression,
        __mul     = Ast.MulExpression,
        __div     = Ast.DivExpression,
        __mod     = Ast.ModExpression,
        __pow     = Ast.PowExpression,
        __concat  = Ast.StrCatExpression,
        __index   = "index",
        __unm     = Ast.NegateExpression,
    }
    local setC, getC = opConstructors[opSet], opConstructors[opGet]
    if not setC or not getC then return nil end
    return VN, value, setC, getC
end

local opKinds = {
    __add = AstKind.AddExpression, __sub = AstKind.SubExpression,
    __mul = AstKind.MulExpression, __div = AstKind.DivExpression,
    __mod = AstKind.ModExpression, __pow = AstKind.PowExpression,
    __concat = AstKind.StrCatExpression, __unm = AstKind.NegateExpression,
}

return {
    apply = function(ctx, ast)
        local root = ast.body
        local replacedReads = 0
        local convertedAssigns = 0
        local unwrappedDecls = 0

        ---------------------------------------------------------------- -- --
        -- cari alias setmetatable & kandidat emptyFn di root
        ---------------------------------------------------------------- -- --
        local setmtVar  -- {scope, id}
        for _, st in ipairs(root.statements) do
            if st.kind == AstKind.LocalVariableDeclaration and #st.ids == 1
               and st.scope == root.scope and #st.expressions == 1
               and st.expressions[1].kind == AstKind.VariableExpression
               and st.expressions[1].scope.isGlobal
               and st.expressions[1].scope:getVariableName(st.expressions[1].id) == "setmetatable" then
                setmtVar = { scope = st.scope, id = st.ids[1], decl = st }
                break
            end
        end
        if not setmtVar then return 0 end

        ---------------------------------------------------------------- -- --
        -- pass utama
        ---------------------------------------------------------------- -- --
        -- info variabel proxy: key "scope:id" -> {VN=, value=, setC=, getC=}
        local proxies = {}
        local emptyFnKey

        local function pkey(scope, id) return tostring(scope) .. ":" .. id end

        visitast(ast, function(node, data)
            ---------------------------------------------------------- previsit
            if node.kind == AstKind.FunctionCallStatement then
                -- EMPTYFN(X <opSet> v) -> X = v
                -- base = read emptyFn: (S <opGet> noise) -> op-expr / index-expr
                local base = node.base
                local sVar
                if base then
                    if base.lhs and isVarExp(base.lhs) then
                        sVar = base.lhs
                    elseif base.rhs and isVarExp(base.rhs) then
                        sVar = base.rhs
                    elseif base.kind == AstKind.IndexExpression
                           and isVarExp(base.base) then
                        sVar = base.base
                    end
                end
                if sVar and pkey(sVar.scope, sVar.id) == emptyFnKey and #node.args >= 1 then
                    local a1 = node.args[1]
                    -- a1 harus setValue op: op(Var(X), rhs) atau Index(Var(X), rhs)
                    local x, rhs
                    if a1.kind == AstKind.AddExpression
                       or a1.kind == AstKind.SubExpression
                       or a1.kind == AstKind.MulExpression
                       or a1.kind == AstKind.DivExpression
                       or a1.kind == AstKind.PowExpression
                       or a1.kind == AstKind.StrCatExpression then
                        if isVarExp(a1.lhs) then
                            x, rhs = a1.lhs, a1.rhs
                        elseif isVarExp(a1.rhs) then
                            x, rhs = a1.rhs, a1.lhs
                        end
                    elseif a1.kind == AstKind.IndexExpression then
                        -- setValue via __index: x[rhs] (pembacaan memicu penulisan)
                        if isVarExp(a1.base) then
                            x, rhs = a1.base, a1.index
                        end
                    end
                    if x and proxies[pkey(x.scope, x.id)] then
                        convertedAssigns = convertedAssigns + 1
                        local newRhs = { rhs }
                        for i = 2, #node.args do
                            table.insert(newRhs, node.args[i])
                        end
                        return Ast.AssignmentStatement(
                            { Ast.AssignmentVariable(x.scope, x.id) },
                            newRhs)
                    end
                end
                return nil
            end

            if node.kind == AstKind.AssignmentStatement then
                -- target AssignmentIndexing(X, VN) -> AssignmentVariable(X)
                for i, lhs in ipairs(node.lhs) do
                    if lhs.kind == AstKind.AssignmentIndexing
                       and lhs.base.kind == AstKind.VariableExpression
                       and lhs.index.kind == AstKind.StringExpression then
                        local p = proxies[pkey(lhs.base.scope, lhs.base.id)]
                        if p and p.VN == lhs.index.value then
                            node.lhs[i] = Ast.AssignmentVariable(lhs.base.scope, lhs.base.id)
                        end
                    end
                end
                return nil
            end

            if node.kind == AstKind.FunctionDeclaration then
                -- function X.VN(...) -> function X(...)
                if #node.indices >= 1 and node.baseId ~= nil then
                    local p = proxies[pkey(node.baseScope, node.baseId)]
                    if p and p.VN == node.indices[1] then
                        table.remove(node.indices, 1)
                    end
                end
                return nil
            end

            if node.kind == AstKind.LocalVariableDeclaration then
                -- deklarasi proxy -> nilai asli
                for i, id in ipairs(node.ids) do
                    local expr = node.expressions[i]
                    if expr then
                        local VN, value, setC, getC =
                            analyzeProxyDecl(ctx, expr, setmtVar)
                        if VN then
                            local key = pkey(node.scope, id)
                            proxies[key] = {
                                VN = VN, value = value, setC = setC, getC = getC,
                            }
                            -- emptyFn?
                            if value.kind == AstKind.FunctionLiteralExpression
                               and #value.args == 0 and #value.body.statements == 0 then
                                emptyFnKey = key
                            end
                            node.expressions[i] = value
                            unwrappedDecls = unwrappedDecls + 1
                        end
                    end
                end
                return nil
            end
            return nil
        end, function(node, data)
            --------------------------------------------------------- postvisit
            -- pembacaan proxy
            if node.__deobf_no_read then return nil end
            local function tryRead(operandNode)
                if operandNode and operandNode.kind == AstKind.VariableExpression
                   and not operandNode.__deobf_read then
                    local p = proxies[pkey(operandNode.scope, operandNode.id)]
                    if p then return p end
                end
                return nil
            end

            -- op biner: salah satu operand = proxy mentah
            if node.lhs and node.rhs then
                local p = tryRead(node.lhs) or tryRead(node.rhs)
                if p then
                    -- hanya kalau node BUKAN setValue op yang baru dibuat
                    -- (tidak mungkin: setValue op sudah dikonversi di previsit)
                    local raw = (node.lhs and node.lhs.kind == AstKind.VariableExpression
                        and not node.lhs.__deobf_read) and node.lhs
                        or ((node.rhs and node.rhs.kind == AstKind.VariableExpression
                        and not node.rhs.__deobf_read) and node.rhs or nil)
                    if raw then
                        replacedReads = replacedReads + 1
                        raw.__deobf_read = true
                        return raw
                    end
                end
                return nil
            end

            -- index: X[noise] untuk proxy dengan opGet == __index
            if node.kind == AstKind.IndexExpression then
                if node.base.kind == AstKind.VariableExpression
                   and not node.base.__deobf_read then
                    local p = proxies[pkey(node.base.scope, node.base.id)]
                    if p and p.getC == "index" then
                        -- index harus literal noise (bukan valueName)
                        if node.index.kind == AstKind.StringExpression
                           and node.index.value ~= p.VN then
                            replacedReads = replacedReads + 1
                            node.base.__deobf_read = true
                            return node.base
                        end
                    end
                end
                return nil
            end
            return nil
        end)

        ---------------------------------------------------------------- -- --
        -- buang deklarasi alias setmetatable & emptyFn bila tidak dipakai
        ---------------------------------------------------------------- -- --
        local function referenced(scope, id)
            local n = 0
            visitast(ast, function(node)
                if node.id ~= nil and node.scope == scope and node.id == id
                   and (node.kind == AstKind.VariableExpression
                        or node.kind == AstKind.AssignmentVariable) then
                    n = n + 1
                end
                return nil
            end, nil)
            return n
        end

        local removed = 0
        for _, st in ipairs(root.statements) do
            if st.kind == AstKind.LocalVariableDeclaration and st.scope == root.scope then
                for i, id in ipairs(st.ids) do
                    local key = pkey(root.scope, id)
                    if key == pkey(setmtVar.scope, setmtVar.id) or key == emptyFnKey then
                        if referenced(root.scope, id) == 0 then
                            st.__deobf_remove_id = id
                        end
                    end
                end
            end
        end
        local out = {}
        for _, st in ipairs(root.statements) do
            if st.__deobf_remove_id then
                removed = removed + 1
                if #st.ids > 1 then
                    -- buang satu pasangan id/expr dari deklarasi multi
                    local ids, exprs = {}, {}
                    for i, id in ipairs(st.ids) do
                        if id ~= st.__deobf_remove_id then
                            table.insert(ids, id)
                            table.insert(exprs, st.expressions[i] or Ast.NilExpression())
                        end
                    end
                    if #ids > 0 then
                        local ns = Ast.LocalVariableDeclaration(st.scope, ids, exprs)
                        table.insert(out, ns)
                    end
                end
            else
                table.insert(out, st)
            end
        end
        root.statements = out

        ctx.markStep("ProxifyLocals")
        return replacedReads + convertedAssigns + unwrappedDecls + removed
    end,
}
]==]
FILES["passes.fold"] = [==[-- ============================================================================
-- pass: fold -- constant folding
--
-- Membalikkan efek NumbersToExpressions dan SplitStrings:
--   - operasi aritmetika antar literal        -> literal
--   - konkatenasi string/number literal       -> string literal
--   - operator unary (-, not, #) pada literal -> literal
--   - perbandingan literal                    -> boolean literal
--   - and/or dengan literal                   -> disederhanakan
--   - if/while/repeat dengan kondisi konstanta -> dead branch dibuang
-- Diulang sampai fixpoint.
-- ============================================================================

local Ast = require("prometheus.ast")
local visitast = require("prometheus.visitast")
local AstKind = Ast.AstKind

local function number(v) return Ast.NumberExpression(v) end
local function bool(v) return Ast.BooleanExpression(v) end
local function str(v) return Ast.StringExpression(v) end

-- konversi angka ke string sesuai semantik Lua 5.1 (lua_tostring, "%.14g")
local function numToStr(v)
    return string.format("%.14g", v)
end

-- truthiness konstanta: true/false/nil -> boolean; unknown -> nil
local function constTruthy(n)
    if n.kind == AstKind.NumberExpression then return true end      -- 0 pun truthy di Lua
    if n.kind == AstKind.StringExpression then return true end      -- "" pun truthy
    if n.kind == AstKind.BooleanExpression then return n.value == true end
    if n.kind == AstKind.NilExpression then return false end
    return nil
end

local function constValue(n)
    if n.kind == AstKind.NumberExpression
        or n.kind == AstKind.StringExpression
        or n.kind == AstKind.BooleanExpression then
        return n.value
    end
    return nil
end

local binOps = {
    [AstKind.AddExpression]  = function(a, b) return a + b end,
    [AstKind.SubExpression]  = function(a, b) return a - b end,
    [AstKind.MulExpression]  = function(a, b) return a * b end,
    [AstKind.DivExpression]  = function(a, b) return a / b end,
    [AstKind.ModExpression]  = function(a, b) return a % b end,
    [AstKind.PowExpression]  = function(a, b) return a ^ b end,
}

local cmpOps = {
    [AstKind.EqualsExpression]          = function(a, b) return a == b end,
    [AstKind.NotEqualsExpression]       = function(a, b) return a ~= b end,
    [AstKind.LessThanExpression]        = function(a, b) return a < b end,
    [AstKind.GreaterThanExpression]     = function(a, b) return a > b end,
    [AstKind.LessThanOrEqualsExpression]    = function(a, b) return a <= b end,
    [AstKind.GreaterThanOrEqualsExpression] = function(a, b) return a >= b end,
}

-- cek kedua operand literal yang sejenis (num-num atau str-str)
local function sameKindConsts(l, r)
    local lv, rv = constValue(l), constValue(r)
    if lv == nil or rv == nil then return nil end
    if type(lv) ~= type(rv) then return nil end
    if type(lv) == "table" then return nil end
    return lv, rv
end

local function foldExpr(node)
    local k = node.kind
    if binOps[k] and node.lhs and node.rhs then
        local lv, rv = sameKindConsts(node.lhs, node.rhs)
        if lv ~= nil and type(lv) == "number" then
            local ok, res = pcall(binOps[k], lv, rv)
            if ok then return number(res) end
        end
    elseif k == AstKind.StrCatExpression and node.lhs and node.rhs then
        local lv, rv = constValue(node.lhs), constValue(node.rhs)
        if lv ~= nil and rv ~= nil and type(lv) ~= "table" and type(rv) ~= "table" then
            local ls = type(lv) == "number" and numToStr(lv) or lv
            local rs = type(rv) == "number" and numToStr(rv) or rv
            return str(ls .. rs)
        end
    elseif cmpOps[k] and node.lhs and node.rhs then
        local lv, rv = sameKindConsts(node.lhs, node.rhs)
        if lv ~= nil then
            return bool(cmpOps[k](lv, rv))
        end
    elseif k == AstKind.NotExpression and node.rhs then
        local t = constTruthy(node.rhs)
        if t ~= nil then return bool(not t) end
    elseif k == AstKind.NegateExpression and node.rhs then
        if node.rhs.kind == AstKind.NumberExpression then
            return number(-node.rhs.value)
        end
    elseif k == AstKind.LenExpression and node.rhs then
        if node.rhs.kind == AstKind.StringExpression then
            return number(#node.rhs.value)
        end
    elseif k == AstKind.AndExpression and node.lhs and node.rhs then
        local t = constTruthy(node.lhs)
        if t == true then return node.rhs end
        if t == false then
            if node.lhs.kind == AstKind.NilExpression then
                return Ast.NilExpression()
            end
            return node.lhs
        end
    elseif k == AstKind.OrExpression and node.lhs and node.rhs then
        local t = constTruthy(node.lhs)
        if t == true then return node.lhs end
        if t == false then return node.rhs end
    end
    return nil
end

-- jenis node ekspresi yang bisa di-fold
local foldableKinds = {}
for k in pairs(binOps) do foldableKinds[k] = true end
for k in pairs(cmpOps) do foldableKinds[k] = true end
foldableKinds[AstKind.StrCatExpression] = true
foldableKinds[AstKind.NotExpression] = true
foldableKinds[AstKind.NegateExpression] = true
foldableKinds[AstKind.LenExpression] = true
foldableKinds[AstKind.AndExpression] = true
foldableKinds[AstKind.OrExpression] = true

local function simplifyStatements(ctx, ast)
    local count = 0
    local function handle(st)
        -- if dengan kondisi konstanta
        if st.kind == AstKind.IfStatement then
            local t = constTruthy(st.condition)
            if t == true then
                count = count + 1
                return st.body.statements
            elseif t == false then
                for _, eif in ipairs(st.elseifs or {}) do
                    local t2 = constTruthy(eif.condition)
                    if t2 == true then
                        count = count + 1
                        return eif.body.statements
                    elseif t2 == nil then
                        return nil -- tidak bisa diputuskan, berhenti
                    end
                end
                if st.elsebody then
                    count = count + 1
                    return st.elsebody.statements
                end
                count = count + 1
                return {} -- seluruh if dibuang
            end
        elseif st.kind == AstKind.WhileStatement then
            local t = constTruthy(st.condition)
            if t == false then
                count = count + 1
                return {}
            end
        elseif st.kind == AstKind.RepeatStatement then
            local t = constTruthy(st.condition)
            if t == true then
                count = count + 1
                return { Ast.DoStatement(st.body) }
            end
        end
        return nil
    end

    -- kunjungi semua block (termasuk di dalam fungsi)
    visitast(ast, function(node)
        if node.kind == AstKind.Block then
            -- proses statements node ini
            local function rec(b)
                local i = 1
                while i <= #b.statements do
                    local st = b.statements[i]
                    local repl = handle(st)
                    if repl then
                        table.remove(b.statements, i)
                        for j, s in ipairs(repl) do
                            table.insert(b.statements, i + j - 1, s)
                        end
                    else
                        i = i + 1
                    end
                end
            end
            rec(node)
        end
        return nil
    end, nil)
    return count
end

return {
    apply = function(ctx, ast)
        local total = 0
        for iter = 1, 40 do
            local n = 0
            visitast(ast, nil, function(node)
                if node.kind and foldableKinds[node.kind] then
                    local repl = foldExpr(node)
                    if repl then
                        n = n + 1
                        return repl
                    end
                end
                return nil
            end)
            local s = simplifyStatements(ctx, ast)
            total = total + n + s
            if n + s == 0 then break end
        end
        return total
    end,
}
]==]
FILES["passes.structurize"] = [==[-- ============================================================================
-- pass: structurize -- mengangkat dispatch VM linear menjadi kode terstruktur
--
-- Input: keluaran pass vm (devirtualisasi) yang berbentuk:
--   function(pos, args, upvals, proxy)
--       local BT = {}; local R1, R2, ...;
--       while pos do
--           if pos == C1 then <stmts> elseif pos == C2 then <stmts> ... end
--       end
--       pos = #proxy; return unpack(RET)
--   end
--
-- Langkah:
--   1. analisis tiap arm `pos == C`: lompatan (pos = N), cabang bersyarat
--      (pos = cond and T or F / bentuk terpecah / ternary), halt (pos =
--      env.WATERMARK / nil), register pos sebagai scratch, dan konstanta
--      register untuk lompatan tak langsung (pos = R48).
--   2. kumpulkan ENTRY (id awal tiap panggilan closure factory + root) --
--      tiap entry = satu fungsi sumber.
--   3. per entry: susun sub-graf menjadi if/else, while cond / while true +
--      break, dan return unpack(RET) pada titik halt.
--   4. ganti arm entry dengan hasil terstruktur; arm non-entry dibuang.
--
-- Defensif: arm/entry yang gagal dianalisis dibiarkan apa adanya.
-- ============================================================================

local Ast = require("prometheus.ast")
local visitast = require("prometheus.visitast")
local AstKind = Ast.AstKind

local DEBUG = false
local function dbg(...)
    if DEBUG then print("STR:", ...) end
end

-- --------------------------------------------------------------- utilitas ---
local function isVarExp(node)
    return node ~= nil
        and (node.kind == AstKind.VariableExpression
             or node.kind == AstKind.AssignmentVariable)
end

local function varKey(node)
    return tostring(node.scope) .. ":" .. node.id
end

local function isNum(node, v)
    if node ~= nil and node.kind == AstKind.NumberExpression then
        if v == nil then return true end
        return node.value == v
    end
    return false
end

-- ------------------------------------------------------ deteksi kontainer ---
local function findDispatchers(ast)
    local out = {}
    visitast(ast, nil, function(node)
        if node.kind == AstKind.FunctionLiteralExpression then
            local body = node.body
            if body == nil then return nil end
            if #node.args < 3 then return nil end
            for _, st in ipairs(body.statements) do
                if st.kind == AstKind.WhileStatement and isVarExp(st.condition) then
                    local pv = st.condition
                    local isParam = false
                    for _, a in ipairs(node.args) do
                        if a.id == pv.id and a.scope == pv.scope then
                            isParam = true
                            break
                        end
                    end
                    if isParam then
                        table.insert(out, {
                            fn = node,
                            posVar = { scope = pv.scope, id = pv.id },
                            whileStat = st,
                        })
                    end
                    return nil
                end
            end
        end
        return nil
    end)
    return out
end

-- ------------------------------------------------------- kumpulkan arm ------
local function armIdFromCond(disp, cond)
    if cond == nil then return nil end
    if cond.kind ~= AstKind.EqualsExpression then return nil end
    if isVarExp(cond.lhs) and cond.lhs.scope == disp.posVar.scope
       and cond.lhs.id == disp.posVar.id
       and cond.rhs.kind == AstKind.NumberExpression then
        return cond.rhs.value
    end
    if isVarExp(cond.rhs) and cond.rhs.scope == disp.posVar.scope
       and cond.rhs.id == disp.posVar.id
       and cond.lhs.kind == AstKind.NumberExpression then
        return cond.lhs.value
    end
    return nil
end

local function collectArms(disp)
    local arms = {}
    local nArm = 0
    local function scanIf(node)
        if node.kind ~= AstKind.IfStatement then return false end
        local id = armIdFromCond(disp, node.condition)
        if id == nil then return false end
        arms[id] = { id = id, block = node.body }
        nArm = nArm + 1
        for _, e in ipairs(node.elseifs or {}) do
            local id2 = armIdFromCond(disp, e.condition)
            if id2 == nil then return false end
            arms[id2] = { id = id2, block = e.body }
            nArm = nArm + 1
        end
        return true
    end
    local ok = true
    for _, st in ipairs(disp.whileStat.body.statements) do
        if st.kind == AstKind.IfStatement then
            if not scanIf(st) then ok = false break end
        elseif st.kind == AstKind.DoStatement then
            for _, s2 in ipairs(st.body.statements) do
                if s2.kind == AstKind.IfStatement then
                    if not scanIf(s2) then ok = false break end
                end
            end
            if not ok then break end
        end
    end
    if not ok then return nil end
    return arms, nArm
end

-- --------------------------------------------------- identifikasi epilog ----
local function findRetInfo(disp)
    local body = disp.fn.body
    local whileIdx = 0
    for i, st in ipairs(body.statements) do
        if st == disp.whileStat then whileIdx = i break end
    end
    for i = whileIdx + 1, #body.statements do
        local st = body.statements[i]
        if st.kind == AstKind.ReturnStatement and #st.args == 1
           and st.args[1].kind == AstKind.FunctionCallExpression then
            local call = st.args[1]
            if isVarExp(call.base) and #call.args == 1
               and isVarExp(call.args[1]) then
                return {
                    unpackVar = { scope = call.base.scope, id = call.base.id },
                    retVar = { scope = call.args[1].scope, id = call.args[1].id },
                }
            end
        end
    end
    return nil
end

-- ------------------------------------------------- analisis loncatan arm ----
local function analyzeArm(disp, arm, retInfo)
    local posVar = disp.posVar
    local stmts = arm.block.statements
    local pkey = "POS:" .. tostring(posVar.scope) .. ":" .. posVar.id

    local function isPosW(node)
        return isVarExp(node) and node.scope == posVar.scope
            and node.id == posVar.id
    end

    local known = {}
    known[pkey] = arm.id

    local function resolve(node)
        if node == nil then return nil end
        if isNum(node) then return node.value end
        if node.kind == AstKind.BooleanExpression then
            return node.value and 1 or 0
        end
        if isVarExp(node) then
            if node.scope == posVar.scope and node.id == posVar.id then
                return known[pkey]
            end
            return known[varKey(node)]
        end
        return nil
    end

    local function scanReads(node, acc)
        if node == nil or type(node) ~= "table" then return end
        if node.kind == AstKind.FunctionLiteralExpression then return end
        if node.kind == AstKind.VariableExpression
           and node.scope == posVar.scope and node.id == posVar.id then
            acc.pos = true
        end
        pcall(function()
            if node.lhs then scanReads(node.lhs, acc); scanReads(node.rhs, acc)
            elseif node.rhs then scanReads(node.rhs, acc) end
            if node.base then scanReads(node.base, acc) end
            if node.index then scanReads(node.index, acc) end
            if node.args then
                for _, a in ipairs(node.args) do scanReads(a, acc) end
            end
            if node.entries then
                for _, e in ipairs(node.entries) do
                    if e.key then scanReads(e.key, acc) end
                    scanReads(e.value, acc)
                end
            end
        end)
    end

    local function stmtReadsPos(st)
        local acc = {}
        if st.kind == AstKind.AssignmentStatement then
            for _, r in ipairs(st.rhs) do scanReads(r, acc) end
            for _, l in ipairs(st.lhs) do
                if l.kind == AstKind.AssignmentIndexing then
                    scanReads(l.base, acc); scanReads(l.index, acc)
                end
            end
        elseif st.kind == AstKind.ReturnStatement then
            for _, r in ipairs(st.args) do scanReads(r, acc) end
        elseif st.kind == AstKind.FunctionCallStatement
            or st.kind == AstKind.PassSelfFunctionCallStatement then
            scanReads(st.base, acc)
            for _, r in ipairs(st.args) do scanReads(r, acc) end
        elseif st.kind == AstKind.IfStatement then
            scanReads(st.condition, acc)
        elseif st.kind == AstKind.WhileStatement then
            scanReads(st.condition, acc)
        elseif st.kind == AstKind.RepeatStatement then
            scanReads(st.condition, acc)
        elseif st.kind == AstKind.LocalVariableDeclaration then
            for _, r in ipairs(st.expressions) do scanReads(r, acc) end
        elseif st.kind == AstKind.ForStatement then
            scanReads(st.initialValue, acc)
            scanReads(st.finalValue, acc)
            scanReads(st.incrementBy, acc)
        elseif st.kind == AstKind.ForInStatement then
            for _, r in ipairs(st.expressions) do scanReads(r, acc) end
        end
        return acc.pos
    end

    -- langkah 1: temukan penulisan pos
    local writes = {}
    for si, st in ipairs(stmts) do
        if st.kind == AstKind.AssignmentStatement then
            for i, lhs in ipairs(st.lhs) do
                if isPosW(lhs) then
                    local r = st.rhs[i]
                    local w = { si = si, pairIdx = i, raw = r }
                    if isNum(r) then
                        w.kind = "num"; w.value = r.value
                    elseif r.kind == AstKind.NilExpression then
                        w.kind = "halt"
                    elseif r.kind == AstKind.IndexExpression and isVarExp(r.base) then
                        w.kind = "halt" -- pos = env.WATERMARK (global nil)
                    elseif r.kind == AstKind.OrExpression
                           and r.lhs.kind == AstKind.AndExpression
                           and isNum(r.rhs) and isNum(r.lhs.rhs) then
                        w.kind = "cond3"
                        w.cond = r.lhs.lhs
                        w.T = r.lhs.rhs.value
                        w.F = r.rhs.value
                    elseif r.kind == AstKind.AndExpression then
                        w.kind = "andHalf"
                        w.cond = r.lhs
                        w.T = resolve(r.rhs)
                    elseif r.kind == AstKind.OrExpression and isVarExp(r.lhs)
                           and isPosW(r.lhs) then
                        w.kind = "orHalf"
                        w.F = resolve(r.rhs)
                    elseif r.kind == AstKind.BooleanExpression then
                        w.kind = "bool"; w.value = r.value and 1 or 0
                    elseif isVarExp(r) then
                        w.kind = "copy"; w.value = resolve(r)
                    else
                        w.kind = "other"
                    end
                    table.insert(writes, w)
                end
            end
        end
        if st.kind == AstKind.AssignmentStatement then
            for i, lhs in ipairs(st.lhs) do
                if isVarExp(lhs) and not isPosW(lhs) then
                    local r = st.rhs[i]
                    if isNum(r) then
                        known[varKey(lhs)] = r.value
                    elseif r.kind == AstKind.BooleanExpression then
                        known[varKey(lhs)] = r.value and 1 or 0
                    else
                        known[varKey(lhs)] = nil
                    end
                end
            end
        end
    end

    -- langkah 2: klasifikasi
    local res = { emit = {}, jumps = {}, conds = {}, halt = false, setsRet = 0 }
    local pendingAnd = nil
    local pendingAndSi = nil
    local skipPairs = {}

    local function markSkip(si, pairIdx)
        skipPairs[si] = skipPairs[si] or {}
        table.insert(skipPairs[si], pairIdx)
    end

    local deadAnd = false
    for wi, w in ipairs(writes) do
        local nextW = writes[wi + 1]
        local limit = nextW and (nextW.si - 1) or #stmts
        local read = false
        for sj = w.si + 1, limit do
            if stmtReadsPos(stmts[sj]) then read = true break end
        end
        local jumpish = false
        if not read then
            if w.kind == "num" then
                table.insert(res.jumps, { target = w.value })
                known[pkey] = w.value
                jumpish = true
            elseif w.kind == "cond3" then
                local ck = resolve(w.cond)
                if ck == 1 then
                    table.insert(res.jumps, { target = w.T })
                elseif ck == 0 then
                    table.insert(res.jumps, { target = w.F })
                else
                    table.insert(res.conds, { cond = w.cond, T = w.T, F = w.F })
                end
                known[pkey] = nil
                jumpish = true
            elseif w.kind == "andHalf" then
                if w.T then
                    pendingAnd = w
                    pendingAndSi = w.si
                    jumpish = true
                else
                    deadAnd = true
                    jumpish = true
                end
                known[pkey] = nil
            elseif w.kind == "orHalf" then
                if pendingAnd and w.F then
                    local ck = resolve(pendingAnd.cond)
                    if ck == 1 then
                        table.insert(res.jumps, { target = pendingAnd.T })
                    elseif ck == 0 then
                        table.insert(res.jumps, { target = w.F })
                    else
                        table.insert(res.conds, {
                            cond = pendingAnd.cond, T = pendingAnd.T, F = w.F,
                        })
                    end
                end
                pendingAnd = nil
                known[pkey] = nil
                jumpish = true
            elseif w.kind == "halt" then
                res.halt = true
                known[pkey] = nil
                jumpish = true
            elseif w.kind == "bool" then
                known[pkey] = w.value
            elseif w.kind == "copy" then
                known[pkey] = w.value
            end
        else
            if w.kind == "bool" or w.kind == "num" or w.kind == "copy" then
                known[pkey] = w.value
            else
                known[pkey] = nil
            end
        end
        if jumpish then markSkip(w.si, w.pairIdx) end
    end

    -- andHalf tanpa pasangan / resolve gagal: arm tidak bisa dianalisis aman
    if deadAnd or pendingAnd then return nil end

    -- tiap arm WAJIB berakhir dgn lompatan/cabang/halt
    if #res.jumps == 0 and #res.conds == 0 and not res.halt then
        return nil
    end

    res.allTempsMoved = true
    -- tanpa ini, pemuatan target bisa MENIMPA register kondisi sebelum
    -- statement if yang dibangun emitter.
    for _, c in ipairs(res.conds) do
        c.tTemps, c.fTemps = {}, {}
        local function valEq(node, v)
            return node ~= nil and node.kind == AstKind.NumberExpression
                and node.value == v
        end
        for si, st in ipairs(stmts) do
            if st.kind == AstKind.AssignmentStatement then
                for i, lhs in ipairs(st.lhs) do
                    if not isPosW(lhs) then
                        local r = st.rhs[i]
                        local which
                        if valEq(r, c.T) then which = "t"
                        elseif valEq(r, c.F) then which = "f" end
                        if which then
                            -- jangan buang bila register dibaca lagi di arm
                            local rkey = isVarExp(lhs) and varKey(lhs) or nil
                            local readAgain = false
                            if rkey then
                                for sj = si + 1, #stmts do
                                    local acc = {}
                                    local writesKey = false
                                    local skipIdxSj = skipPairs[sj]
                                    local function scanWr(node2)
                                        if node2 == nil
                                           or type(node2) ~= "table" then
                                            return
                                        end
                                        if isVarExp(node2)
                                           and varKey(node2) == rkey then
                                            writesKey = true
                                        end
                                    end
                                    local function scanRd(node2)
                                        if node2 == nil
                                           or type(node2) ~= "table" then
                                            return
                                        end
                                        if node2.kind == AstKind.FunctionLiteralExpression then
                                            return
                                        end
                                        if isVarExp(node2)
                                           and varKey(node2) == rkey then
                                            acc.hit = true
                                        end
                                        pcall(function()
                                            if node2.lhs then
                                                scanRd(node2.lhs)
                                                scanRd(node2.rhs)
                                            elseif node2.rhs then
                                                scanRd(node2.rhs)
                                            end
                                            if node2.base then scanRd(node2.base) end
                                            if node2.index then scanRd(node2.index) end
                                            if node2.args then
                                                for _, a2 in ipairs(node2.args) do
                                                    scanRd(a2)
                                                end
                                            end
                                            if node2.entries then
                                                for _, e2 in ipairs(node2.entries) do
                                                    if e2.key then scanRd(e2.key) end
                                                    scanRd(e2.value)
                                                end
                                            end
                                        end)
                                    end
                                    local st2 = stmts[sj]
                                    if st2.kind == AstKind.AssignmentStatement then
                                        -- jangan hitung pembacaan oleh mesin
                                        -- lompatan (pasangan yang di-skip)
                                        for pi2, r2 in ipairs(st2.rhs) do
                                            local skipped = false
                                            if skipIdxSj then
                                                for _, sk2 in ipairs(skipIdxSj) do
                                                    if sk2 == pi2 then
                                                        skipped = true
                                                        break
                                                    end
                                                end
                                            end
                                            if not skipped then scanRd(r2) end
                                        end
                                        for _, l2 in ipairs(st2.lhs) do
                                            if l2.kind == AstKind.AssignmentIndexing then
                                                scanRd(l2.base); scanRd(l2.index)
                                            end
                                            scanWr(l2)
                                        end
                                        if writesKey then
                                            -- register ditulis ulang sebelum
                                            -- dibaca: temp-load mati, aman
                                            -- dipindah
                                            break
                                        end
                                    elseif st2.kind == AstKind.ReturnStatement then
                                        for _, r2 in ipairs(st2.args) do scanRd(r2) end
                                    elseif st2.kind == AstKind.FunctionCallStatement then
                                        scanRd(st2.base)
                                        for _, r2 in ipairs(st2.args) do scanRd(r2) end
                                    elseif st2.kind == AstKind.IfStatement then
                                        scanRd(st2.condition)
                                    elseif st2.kind == AstKind.LocalVariableDeclaration then
                                        for _, r2 in ipairs(st2.expressions or {}) do
                                            scanRd(r2)
                                        end
                                        for _, l2 in ipairs(st2.ids or {}) do
                                            -- ids berupa angka id variabel
                                            if tostring(st2.scope) .. ":"
                                               .. tostring(l2) == rkey then
                                                writesKey = true
                                            end
                                        end
                                        if writesKey then break end
                                    end
                                    if acc.hit then readAgain = true break end
                                    if writesKey then break end
                                end
                            end
                            -- TIDAK memindahkan: temp-load dibiarkan di
                            -- posisi aslinya.
                        end
                    end
                end
        end
    end

    -- langkah 3: susun daftar emit
    local retKey = retInfo
        and (tostring(retInfo.retVar.scope) .. ":" .. retInfo.retVar.id) or nil
    for si, st in ipairs(stmts) do
        local skipIdx = skipPairs[si]
        if st.kind == AstKind.AssignmentStatement then
            -- deteksi RET = {...}
            for i, lhs in ipairs(st.lhs) do
                if isVarExp(lhs) and retKey
                   and tostring(lhs.scope) .. ":" .. tostring(lhs.id) == retKey
                   and st.rhs[i]
                   and st.rhs[i].kind == AstKind.TableConstructorExpression then
                    res.setsRet = res.setsRet + 1
                end
            end
            if skipIdx then
                local nl, nr = {}, {}
                for i, lhs in ipairs(st.lhs) do
                    local dropped = false
                    for _, pi in ipairs(skipIdx) do
                        if pi == i then dropped = true break end
                    end
                    if not dropped then
                        table.insert(nl, lhs)
                        table.insert(nr, st.rhs[i])
                    end
                end
                if #nl == #st.lhs then
                    table.insert(res.emit, st)
                elseif #nl > 0 then
                    table.insert(res.emit, Ast.AssignmentStatement(nl, nr))
                end
            else
                table.insert(res.emit, st)
            end
        else
            table.insert(res.emit, st)
        end
    end

    return res
end
end

-- ------------------------------------------------------------- CFG ----------
local function buildCFG(disp, arms, retInfo)
    local info = {}
    for id, arm in pairs(arms) do
        local okA, a = pcall(analyzeArm, disp, arm, retInfo)
        if okA and a then
            a.id = id
            a.arm = arm
            info[id] = a
            if DEBUG then
                local tg = {}
                for _, j in ipairs(a.jumps) do tg[#tg+1] = "->" .. tostring(j.target) end
                for _, c in ipairs(a.conds) do tg[#tg+1] = "?" .. c.T .. "/" .. c.F end
                if a.halt then tg[#tg+1] = "HALT" end
                dbg("arm", id, table.concat(tg, " "), "emit=" .. #a.emit)
            end
        end
    end
    return info
end

-- ------------------------------------------------------- entry factory ------
-- Entry = panggilan <var>(<id konstanta besar>, <table>) di seluruh AST.
-- False positive tidak mungkin masuk karena id harus cocok dgn arm id (hash
-- 44-bit) saat difilter lewat info[].
local function findEntries(ast, info)
    local entries = {}
    visitast(ast, nil, function(node)
        if node.kind == AstKind.FunctionCallExpression
           and node.base and isVarExp(node.base)
           and #node.args >= 1
           and isNum(node.args[1])
           and node.args[1].value == math.floor(node.args[1].value)
           and node.args[1].value >= 1000 then
            local okArgs = (#node.args == 1)
                or (node.args[2] and node.args[2].kind == AstKind.TableConstructorExpression)
            if okArgs then
                local id = node.args[1].value
                if info[id] and not entries[id] then
                    entries[id] = { id = id }
                end
            end
        end
        return nil
    end)
    return entries
end

-- ------------------------------------------------------- struktur per entry -
local function structureEntry(info, entryId, retInfo)
    local loopBody = {}

    -- jangkauan
    local reach = {}
    local stack = { entryId }
    while #stack > 0 do
        local b = table.remove(stack)
        if not reach[b] and info[b] then
            reach[b] = true
            local a = info[b]
            for _, j in ipairs(a.jumps) do table.insert(stack, j.target) end
            for _, c in ipairs(a.conds) do
                table.insert(stack, c.T)
                table.insert(stack, c.F)
            end
        end
    end

    -- buang SCC murni-jebakan: siklus tanpa keluar & tanpa halt (trap
    -- infinite-loop Anti-Tamper). Tanpa ini DFS mengira ada back-edge sungguhan
    -- dan seluruh rantai terbungkus while-palsu.
    do
        local idxOf, low, onstk = {}, {}, {}
        local sccStack = {}
        local counter = 0
        local sccs = {}
        local function strongly(v)
            counter = counter + 1
            idxOf[v] = counter
            low[v] = counter
            table.insert(sccStack, v)
            onstk[v] = true
            local a = info[v]
            local succs = {}
            if a then
                for _, j in ipairs(a.jumps) do
                    if reach[j.target] and info[j.target] then
                        table.insert(succs, j.target)
                    end
                end
                for _, c in ipairs(a.conds) do
                    if reach[c.T] and info[c.T] then table.insert(succs, c.T) end
                    if reach[c.F] and info[c.F] then table.insert(succs, c.F) end
                end
            end
            for _, w in ipairs(succs) do
                if idxOf[w] == nil then
                    strongly(w)
                    if low[w] < low[v] then low[v] = low[w] end
                elseif onstk[w] then
                    if idxOf[w] < low[v] then low[v] = idxOf[w] end
                end
            end
            if low[v] == idxOf[v] then
                local comp = {}
                while true do
                    local w = table.remove(sccStack)
                    onstk[w] = false
                    comp[w] = true
                    if w == v then break end
                end
                sccs[#sccs + 1] = comp
            end
        end
        for b in pairs(reach) do
            if idxOf[b] == nil then strongly(b) end
        end
        local killed = 0
        for _, comp in ipairs(sccs) do
            local size, hasHalt, hasExit = 0, false, false
            local list = {}
            for b in pairs(comp) do
                size = size + 1
                table.insert(list, b)
                if info[b] and info[b].halt then hasHalt = true end
                local a = info[b]
                if a then
                    for _, j in ipairs(a.jumps) do
                        if not comp[j.target] then hasExit = true end
                    end
                    for _, c in ipairs(a.conds) do
                        if not comp[c.T] then hasExit = true end
                        if not comp[c.F] then hasExit = true end
                    end
                end
            end
            if size >= 2 and not hasHalt and not hasExit then
                for _, b in ipairs(list) do
                    info[b] = nil
                    reach[b] = nil
                    killed = killed + 1
                end
            end
        end
        if killed > 0 then
        end
    end

    -- back edges via DFS
    local visited, onstack = {}, {}
    local backTo = {}
    local function dfs(b)
        visited[b] = true
        onstack[b] = true
        local a = info[b]
        local succs = {}
        for _, j in ipairs(a.jumps) do
            if reach[j.target] then table.insert(succs, j.target) end
        end
        for _, c in ipairs(a.conds) do
            if reach[c.T] then table.insert(succs, c.T) end
            if reach[c.F] then table.insert(succs, c.F) end
        end
        for _, s in ipairs(succs) do
            if not visited[s] then
                dfs(s)
            elseif onstack[s] then
                backTo[s] = backTo[s] or {}
                table.insert(backTo[s], b)
            end
        end
        onstack[b] = false
    end
    dfs(entryId)

    -- body loop alami
    for h in pairs(backTo) do
        local body = { [h] = true }
        local stk = {}
        for _, f in ipairs(backTo[h]) do
            if f ~= h then table.insert(stk, f) end
        end
        while #stk > 0 do
            local b = table.remove(stk)
            if not body[b] then
                body[b] = true
                for id, a in pairs(info) do
                    if reach[id] and not body[id] then
                        local isPred = false
                        for _, j in ipairs(a.jumps) do
                            if j.target == b then isPred = true break end
                        end
                        if not isPred then
                            for _, c in ipairs(a.conds) do
                                if c.T == b or c.F == b then isPred = true break end
                            end
                        end
                        if isPred and id ~= h then table.insert(stk, id) end
                    end
                end
            end
        end
        loopBody[h] = body
    end

    -- -------------------------------------------------- emission ------------
    local emitted = {}

    local function mkReturn(setsRet)
        if setsRet and retInfo then
            return Ast.ReturnStatement({
                Ast.FunctionCallExpression(
                    Ast.VariableExpression(retInfo.unpackVar.scope, retInfo.unpackVar.id),
                    { Ast.VariableExpression(retInfo.retVar.scope, retInfo.retVar.id) }),
            })
        end
        return Ast.ReturnStatement({})
    end

    local function bfsReach(start)
        local seen, dist = {}, {}
        seen[start] = true
        dist[start] = 0
        local q = { { b = start, d = 0 } }
        while #q > 0 do
            local cur = table.remove(q, 1)
            local a = info[cur.b]
            if a then
                local targets = {}
                for _, j in ipairs(a.jumps) do table.insert(targets, j.target) end
                for _, c in ipairs(a.conds) do
                    table.insert(targets, c.T)
                    table.insert(targets, c.F)
                end
                for _, t in ipairs(targets) do
                    if info[t] and not seen[t] then
                        seen[t] = true
                        dist[t] = cur.d + 1
                        table.insert(q, { b = t, d = cur.d + 1 })
                    end
                end
            end
        end
        return seen, dist
    end

    local function findJoin(T, F)
        local sT, dT = bfsReach(T)
        local sF, dF = bfsReach(F)
        local best, bestScore
        for b in pairs(sT) do
            if sF[b] then
                local score = dT[b] + dF[b]
                if not best or score < bestScore then
                    best = b
                    bestScore = score
                end
            end
        end
        return best
    end

    local emitFlow
    emitFlow = function(b, ctx)
        local stats = {}
        local cur = b
        local guard = 0
        while true do
            guard = guard + 1
            if guard > 8000 then
                table.insert(stats, mkReturn(false))
                return stats
            end
            if cur == nil then return stats end
            if ctx.loopSet and not ctx.loopSet[cur] then
                table.insert(stats, Ast.BreakStatement())
                return stats
            end
            if ctx.stop == cur then return stats end
            if ctx.header and cur == ctx.header then return stats end
            if emitted[cur] then return stats end
            local a = info[cur]
            if not a then return stats end
            if ctx.path and ctx.path[cur] then return stats end
            emitted[cur] = true
            if ctx.path then ctx.path[cur] = true end

            -- LOOP HEADER? (nested: header != header loop saat ini)
            if loopBody[cur] and cur ~= ctx.header then
                local body = loopBody[cur]
                local headStats = {}
                for _, st in ipairs(a.emit) do table.insert(headStats, st) end
                local condNode, invCond, bodyStart, after
                local cond = a.conds[1]
                if cond and #a.jumps == 0 then
                    local tin = body[cond.T]
                    local fin = body[cond.F]
                    if tin and not fin then
                        condNode = cond.cond; bodyStart = cond.T; after = cond.F
                    elseif fin and not tin then
                        condNode = cond.cond; invCond = true
                        bodyStart = cond.F; after = cond.T
                    end
                end
                local isEmptyHead = #headStats == 0
                local bodyStats = {}
                local start = bodyStart or (a.jumps[1] and a.jumps[1].target)
                if start and info[start] and body[start] then
                    local inner = {
                        path = { [cur] = true },
                        loopSet = body,
                        header = cur,
                    }
                    bodyStats = emitFlow(start, inner)
                end
                -- temp-load target cabang ikut ke tempatnya:
                --  T (tetap di loop)  -> awal body
                --  F (keluar loop)    -> setelah while
                local fTemps = cond and cond.fTemps or nil
                local tTemps = cond and cond.tTemps or nil
                local armScope = a.arm.block.scope
                local whileStat
                if condNode and isEmptyHead then
                    local cex = condNode
                    if invCond then
                        cex = Ast.NotExpression(cex)
                    end
                    whileStat = Ast.WhileStatement(
                        Ast.Block(bodyStats, armScope), cex)
                else
                    local allStats = {}
                    for _, st in ipairs(headStats) do table.insert(allStats, st) end
                    if condNode then
                        local cex = condNode
                        local brk = Ast.IfStatement(
                            invCond and cex or Ast.NotExpression(cex),
                            Ast.Block({ Ast.BreakStatement() }, armScope),
                            {}, nil)
                        table.insert(allStats, brk)
                    end
                    for _, st in ipairs(bodyStats) do table.insert(allStats, st) end
                    whileStat = Ast.WhileStatement(
                        Ast.Block(allStats, armScope),
                        Ast.BooleanExpression(true))
                end
                if tTemps then
                    for i = #tTemps, 1, -1 do
                        local tp = tTemps[i]
                        table.insert(bodyStats, 1, Ast.AssignmentStatement(
                            { tp.lhs }, { tp.rhs }))
                    end
                end
                table.insert(stats, whileStat)
                if fTemps then
                    for _, fp in ipairs(fTemps) do
                        table.insert(stats, Ast.AssignmentStatement(
                            { fp.lhs }, { fp.rhs }))
                    end
                end
                if after and info[after] and not emitted[after]
                   and (not ctx.loopSet or ctx.loopSet[after]) then
                    cur = after
                else
                    return stats
                end
            else
                for _, st in ipairs(a.emit) do table.insert(stats, st) end
                if a.halt then
                    table.insert(stats, mkReturn(a.setsRet > 0))
                    return stats
                end
                if #a.conds > 0 then
                    local c = a.conds[1]
                    if c.T == c.F then
                        cur = c.T
                    else
                        local join = findJoin(c.T, c.F)
                        local ctxT = { path = {}, loopSet = ctx.loopSet,
                                       header = ctx.header, stop = join }
                        local ctxF = { path = {}, loopSet = ctx.loopSet,
                                       header = ctx.header, stop = join }
                        local tStats = emitFlow(c.T, ctxT)
                        local fStats = emitFlow(c.F, ctxF)
                        -- temp-load target ikut ke cabangnya (urutan asli)
                        if c.tTemps then
                            for i = #c.tTemps, 1, -1 do
                                local tp = c.tTemps[i]
                                table.insert(tStats, 1, Ast.AssignmentStatement(
                                    { tp.lhs }, { tp.rhs }))
                            end
                        end
                        if c.fTemps then
                            for i = #c.fTemps, 1, -1 do
                                local fp = c.fTemps[i]
                                table.insert(fStats, 1, Ast.AssignmentStatement(
                                    { fp.lhs }, { fp.rhs }))
                            end
                        end
                        local bScope = a.arm.block.scope
                        local tBlock = Ast.Block(tStats, bScope)
                        if join == nil then
                            if #fStats > 0 then
                                table.insert(stats, Ast.IfStatement(c.cond,
                                    tBlock, {}, Ast.Block(fStats, bScope)))
                            else
                                table.insert(stats, Ast.IfStatement(c.cond,
                                    tBlock, {}, nil))
                            end
                            return stats
                        end
                        if #fStats > 0 then
                            table.insert(stats, Ast.IfStatement(c.cond, tBlock,
                                {}, Ast.Block(fStats, bScope)))
                        else
                            table.insert(stats, Ast.IfStatement(c.cond, tBlock,
                                {}, nil))
                        end
                        cur = join
                    end
                elseif #a.jumps > 0 then
                    cur = a.jumps[1].target
                else
                    table.insert(stats, mkReturn(false))
                    return stats
                end
            end
        end
    end

    local stats = emitFlow(entryId, { path = {} })
    -- jaring pengaman: arm harus berakhir dgn return
    if #stats > 0 and stats[#stats].kind ~= AstKind.ReturnStatement then
        table.insert(stats, Ast.ReturnStatement({}))
    elseif #stats == 0 then
        stats = { mkReturn(false) }
    end
    return stats
end

-- ================================================================== APPLY ==
local function applyDispatcher(ctx, ast, disp)
    local arms, nArm = collectArms(disp)
    if not arms or nArm == 0 then return 0 end

    local retInfo = findRetInfo(disp)
    if not retInfo then return 0 end

    local info = buildCFG(disp, arms, retInfo)

    -- semua arm yang TERJANGKAU dari sebuah entry harus teranalisis
    local function reachOf(start)
        local reach = {}
        local stack = { start }
        local complete = true
        while #stack > 0 do
            local b = table.remove(stack)
            if not reach[b] then
                if not info[b] then
                    complete = false
                    reach[b] = true
                else
                    reach[b] = true
                    local a = info[b]
                    for _, j in ipairs(a.jumps) do table.insert(stack, j.target) end
                    for _, c in ipairs(a.conds) do
                        table.insert(stack, c.T)
                        table.insert(stack, c.F)
                    end
                end
            end
        end
        return reach, complete
    end

    local entryMap = findEntries(ast, info)
    local entryList = {}
    for id in pairs(entryMap) do table.insert(entryList, id) end
    if #entryList == 0 then return 0 end

    local goodEntries = {}
    for _, e in ipairs(entryList) do
        local r, complete = reachOf(e)
        local shared = false
        for _, e2 in ipairs(entryList) do
            if e2 ~= e and r[e2] then shared = true break end
        end
        -- temp-load cabang yang tak bisa dipindah bersih => jangan strukturkan
        local tempsOk = true
        for b in pairs(r) do
            if info[b] and info[b].allTempsMoved == false then
                tempsOk = false
                break
            end
        end
        if complete and not shared and tempsOk then table.insert(goodEntries, e) end
    end
    if #goodEntries == 0 then return 0 end

    local structured = {}
    local nOk = 0
    for _, e in ipairs(goodEntries) do
        local okS, stats = pcall(structureEntry, info, e, retInfo)
        if okS and stats and #stats > 0 then
            structured[e] = stats
            nOk = nOk + 1
        else
        end
    end
    if nOk == 0 then return 0 end

    -- bangun ulang if-chain
    local ordered = {}
    for id in pairs(structured) do table.insert(ordered, id) end
    table.sort(ordered)
    local firstId, elseifs = nil, {}
    for _, id in ipairs(ordered) do
        local armScope = arms[id].block.scope
        local blk = Ast.Block(structured[id], armScope)
        if not firstId then
            firstId = id
        else
            table.insert(elseifs, {
                condition = Ast.EqualsExpression(
                    Ast.VariableExpression(disp.posVar.scope, disp.posVar.id),
                    Ast.NumberExpression(id)),
                body = blk,
            })
        end
    end

    local firstCond = Ast.EqualsExpression(
        Ast.VariableExpression(disp.posVar.scope, disp.posVar.id),
        Ast.NumberExpression(firstId))
    local newIf = Ast.IfStatement(firstCond,
        Ast.Block(structured[firstId], arms[firstId].block.scope),
        elseifs, nil)

    local wbody = disp.whileStat.body
    local replaced = false
    for i, st in ipairs(wbody.statements) do
        if st.kind == AstKind.IfStatement then
            wbody.statements[i] = newIf
            replaced = true
            break
        elseif st.kind == AstKind.DoStatement then
            for j, s2 in ipairs(st.body.statements) do
                if s2.kind == AstKind.IfStatement then
                    st.body.statements[j] = newIf
                    replaced = true
                    break
                end
            end
            if replaced then break end
        end
    end
    if not replaced then return 0 end

    ctx.markStep("VM-struktur-pemulihan")
    return nOk
end

return {
    apply = function(ctx, ast)
        local total = 0
        local disps = findDispatchers(ast)
        for _, disp in ipairs(disps) do
            local ok, n = pcall(applyDispatcher, ctx, ast, disp)
            if ok and n then total = total + n end
        end
        if total > 0 then
            ctx.log("struktur: " .. total .. " fungsi dipulihkan dari dispatch")
        end
        return total
    end,
}
]==]
FILES["passes.splitstrings"] = [==[-- ============================================================================
-- pass: splitstrings -- membalikkan SplitStrings
--
-- SplitStrings memecah string menjadi potongan yang disambung ulang:
--   strcat : "abc" .. "def"               (ditangani pass fold)
--   table  : CONCAT({"abc","def"})        (CONCAT = alias table.concat)
--   custom : CFUNC({1,3,2,..., {"ab","cd",...}})
--            varian 1: tabel index terakhir berisi potongan, sisanya permutasi
--            varian 2: setengah pertama index, setengah kedua potongan
-- ============================================================================

local Ast = require("prometheus.ast")
local visitast = require("prometheus.visitast")
local AstKind = Ast.AstKind

local function isVarExp(node)
    return node ~= nil and node.kind == AstKind.VariableExpression
end

-- deteksi fungsi custom varian 1:
--   function(t) local st, s = t[#t], ""; for i=1,#st do s = s .. st[t[i]] end return s end
local function analyzeCustom1(fn)
    local body = fn.body
    if #body.statements ~= 3 then return nil end
    local d = body.statements[1]
    if d.kind ~= AstKind.LocalVariableDeclaration or #d.ids ~= 2 then return nil end
    local e1 = d.expressions[1]
    if not (e1 and e1.kind == AstKind.IndexExpression
        and isVarExp(e1.base) and e1.base.scope == fn.args[1].scope
        and e1.base.id == fn.args[1].id
        and e1.index.kind == AstKind.LenExpression
        and e1.index.rhs.kind == AstKind.VariableExpression
        and e1.index.rhs.scope == fn.args[1].scope
        and e1.index.rhs.id == fn.args[1].id) then return nil end
    local e2 = d.expressions[2]
    if not (e2 and e2.kind == AstKind.StringExpression and e2.value == "") then return nil end
    -- for loop: for i=1,#st do s = s .. st[t[i]] end
    local fs = body.statements[2]
    if fs.kind ~= AstKind.ForStatement then return nil end
    local ret = body.statements[3]
    if ret.kind ~= AstKind.ReturnStatement or #ret.args ~= 1 then return nil end
    if ret.args[1].kind ~= AstKind.VariableExpression
       or ret.args[1].scope ~= d.scope or ret.args[1].id ~= d.ids[2] then return nil end
    return { variant = 1 }
end

-- deteksi fungsi custom varian 2:
--   function(t) local s = ""; for i=1,#t/2 do s = s .. t[#t/2 + t[i]] end return s end
local function analyzeCustom2(fn)
    local body = fn.body
    if #body.statements ~= 3 then return nil end
    local d = body.statements[1]
    if d.kind ~= AstKind.LocalVariableDeclaration or #d.ids ~= 1 then return nil end
    local e1 = d.expressions[1]
    if not (e1 and e1.kind == AstKind.StringExpression and e1.value == "") then return nil end
    local fs = body.statements[2]
    if fs.kind ~= AstKind.ForStatement then return nil end
    local ret = body.statements[3]
    if ret.kind ~= AstKind.ReturnStatement or #ret.args ~= 1 then return nil end
    if ret.args[1].kind ~= AstKind.VariableExpression
       or ret.args[1].scope ~= d.scope or ret.args[1].id ~= d.ids[1] then return nil end
    return { variant = 2 }
end

-- evaluasi hasil custom concat dari tabel literal argumen
local function evalCustom(variant, tbl)
    if variant == 1 then
        local st = tbl[#tbl]
        if type(st) ~= "table" then return nil end
        local s = ""
        for i = 1, #st do
            local v = st[tbl[i]]
            if type(v) ~= "string" then return nil end
            s = s .. v
        end
        return s
    else
        local n = #tbl / 2
        if n ~= math.floor(n) or n == 0 then return nil end
        local s = ""
        for i = 1, n do
            local v = tbl[n + tbl[i]]
            if type(v) ~= "string" then return nil end
            s = s .. v
        end
        return s
    end
end

return {
    apply = function(ctx, ast)
        local count = 0

        -- 1) temukan fungsi custom & alias table.concat (local yang di-assign)
        local customFuncs = {}   -- key -> {variant=}
        local concatAlias = {}   -- key -> true (alias table.concat)

        local function keyOf(scope, id) return tostring(scope) .. ":" .. id end

        visitast(ast, function(node)
            if node.kind == AstKind.Block then
                for _, st in ipairs(node.statements) do
                    if st.kind == AstKind.LocalVariableDeclaration then
                        for i, id in ipairs(st.ids) do
                            local e = st.expressions[i]
                            if e then
                                if e.kind == AstKind.FunctionLiteralExpression then
                                    local a1 = analyzeCustom1(e) or analyzeCustom2(e)
                                    if a1 then
                                        customFuncs[keyOf(st.scope, id)] = a1
                                    end
                                elseif e.kind == AstKind.IndexExpression
                                       and isVarExp(e.base)
                                       and e.base.scope.isGlobal
                                       and e.base.scope:getVariableName(e.base.id) == "table"
                                       and e.index.kind == AstKind.StringExpression
                                       and e.index.value == "concat" then
                                    concatAlias[keyOf(st.scope, id)] = true
                                elseif isVarExp(e) and e.scope.isGlobal
                                       and e.scope:getVariableName(e.id) == "table" then
                                    concatAlias[keyOf(st.scope, id)] = true
                                end
                            end
                        end
                    end
                end
            end
            return nil
        end, nil)

        -- 2) ganti pemanggilan
        visitast(ast, nil, function(node)
            if node.kind ~= AstKind.FunctionCallExpression then return nil end
            if not isVarExp(node.base) or #node.args ~= 1 then return nil end
            local key = keyOf(node.base.scope, node.base.id)
            local arg = node.args[1]
            if arg.kind ~= AstKind.TableConstructorExpression then return nil end

            -- table.concat alias: semua entry string literal
            if concatAlias[key] then
                local ok, s = true, nil
                local parts = {}
                for _, e in ipairs(arg.entries) do
                    if e.kind ~= AstKind.TableEntry
                       or e.value.kind ~= AstKind.StringExpression then
                        ok = false break
                    end
                    table.insert(parts, e.value.value)
                end
                if ok then
                    s = table.concat(parts)
                    count = count + 1
                    return Ast.StringExpression(s)
                end
                return nil
            end

            -- custom function
            local cf = customFuncs[key]
            if cf then
                -- bangun tabel literal
                local ok, tbl = pcall(function()
                    local t = {}
                    for _, e in ipairs(arg.entries) do
                        if e.kind == AstKind.TableEntry then
                            local v = e.value
                            if v.kind == AstKind.NumberExpression
                               or v.kind == AstKind.StringExpression then
                                t[#t + 1] = v.value
                            elseif v.kind == AstKind.TableConstructorExpression then
                                local inner = {}
                                for _, e2 in ipairs(v.entries) do
                                    if e2.kind == AstKind.TableEntry
                                       and e2.value.kind == AstKind.StringExpression then
                                        inner[#inner + 1] = e2.value.value
                                    else
                                        error("bukan literal")
                                    end
                                end
                                t[#t + 1] = inner
                            else
                                error("bukan literal")
                            end
                        else
                            error("bukan literal")
                        end
                    end
                    return t
                end)
                if ok then
                    local s = evalCustom(cf.variant, tbl)
                    if s then
                        count = count + 1
                        return Ast.StringExpression(s)
                    end
                end
            end
            return nil
        end)

        -- 3) buang deklarasi fungsi custom / alias concat yang sudah tidak dipakai
        visitast(ast, function(node)
            if node.kind == AstKind.Block then
                local out = {}
                for _, st in ipairs(node.statements) do
                    local drop = false
                    if st.kind == AstKind.LocalVariableDeclaration then
                        for i, id in ipairs(st.ids) do
                            local k = keyOf(st.scope, id)
                            if customFuncs[k] or concatAlias[k] then
                                drop = true
                            end
                        end
                    end
                    if not drop then table.insert(out, st) end
                end
                node.statements = out
            end
            return nil
        end, nil)

        if count > 0 then ctx.markStep("SplitStrings") end
        return count
    end,
}
]==]
FILES["passes.constarray"] = [==[-- ============================================================================
-- pass: constarray -- membalikkan ConstantArray
--
-- ConstantArray memindahkan konstanta ke array + fungsi getter:
--   local ARR = {...}                          -- array konstanta (ter-enkode)
--   local function GETTER(a) return ARR[a + K] end
--   for i, v in ipairs({{1,LEN},{1,SHIFT},{SHIFT+1,LEN}}) do ... end  -- rotasi
--   do ... end                                  -- dekode base64/base85/mixed
--   local W = {["nm"] = function(...) return GETTER(x + off) end, ...}  -- wrapper
--
-- Strategi: identifikasi struktur di AST, jalankan bagian deklarasi+rotasi+dekode
-- secara sandbox (aman, stdlib saja) untuk mendapatkan isi array final,
-- lalu ganti setiap pemanggilan GETTER(...) / W["...](...) dengan literal.
-- ============================================================================

local Ast = require("prometheus.ast")
local visitast = require("prometheus.visitast")
local AstKind = Ast.AstKind

local function isVarLike(node, scope, id)
    if not node then return false end
    if node.kind ~= AstKind.VariableExpression and node.kind ~= AstKind.AssignmentVariable then
        return false
    end
    return node.scope == scope and node.id == id
end

local function constNum(node)
    if node and node.kind == AstKind.NumberExpression then return node.value end
    return nil
end

-- analisis body getter: return ARR[arg + delta]
-- mengembalikan: arrScope, arrId, argScope, argId, delta (atau nil)
local function analyzeGetter(fnLiteral)
    local body = fnLiteral.body
    if #body.statements ~= 1 then return nil end
    local ret = body.statements[1]
    if ret.kind ~= AstKind.ReturnStatement or #ret.args ~= 1 then return nil end
    local idx = ret.args[1]
    if idx.kind ~= AstKind.IndexExpression then return nil end
    local base, key = idx.base, idx.index
    if base.kind ~= AstKind.VariableExpression then return nil end
    local delta
    if key.kind == AstKind.AddExpression or key.kind == AstKind.SubExpression then
        local l, r = key.lhs, key.rhs
        if l.kind ~= AstKind.VariableExpression then return nil end
        local d = constNum(r)
        if d == nil then return nil end
        delta = (key.kind == AstKind.AddExpression) and d or -d
        return base.scope, base.id, l.scope, l.id, delta
    end
    return nil
end

-- unparse satu statement (TopNode wrapper)
local function unparseStatement(ctx, st, scope)
    local top = Ast.TopNode(Ast.Block({ st }, scope))
    return ctx.unparse(top)
end

return {
    apply = function(ctx, ast)
        local root = ast.body
        local count = 0

        ---------------------------------------------------------------- -- --
        -- 1) kumpulkan kandidat arr/getter di root lalu pasangkan by arrId
        ---------------------------------------------------------------- -- --
        local arrs, getters = {}, {}
        for _, st in ipairs(root.statements) do
            if st.kind == AstKind.LocalVariableDeclaration and #st.ids == 1
               and #st.expressions == 1 and st.scope == root.scope
               and st.expressions[1].kind == AstKind.TableConstructorExpression then
                local tb = st.expressions[1]
                local ok = #tb.entries >= 2
                if ok then
                    for _, e in ipairs(tb.entries) do
                        if e.kind ~= AstKind.TableEntry then ok = false break end
                        local v = e.value
                        if v.kind ~= AstKind.NumberExpression
                           and v.kind ~= AstKind.StringExpression
                           and v.kind ~= AstKind.BooleanExpression then
                            ok = false break
                        end
                    end
                end
                if ok then table.insert(arrs, st) end
            elseif st.kind == AstKind.LocalFunctionDeclaration and #st.args == 1
                   and st.scope == root.scope then
                local fl = Ast.FunctionLiteralExpression(st.args, st.body)
                local aScope, aId, gScope, gId, delta = analyzeGetter(fl)
                if aScope == root.scope then
                    table.insert(getters, {
                        decl = st, fn = fl, arrId = aId,
                        argScope = gScope, argId = gId, delta = delta,
                    })
                end
            elseif st.kind == AstKind.LocalVariableDeclaration and #st.ids == 1
                   and #st.expressions == 1 and st.scope == root.scope
                   and st.expressions[1].kind == AstKind.FunctionLiteralExpression
                   and #st.expressions[1].args == 1 then
                -- getter hasil unwrap ProxifyLocals: local F = function(a) ... end
                local fl = st.expressions[1]
                local aScope, aId, gScope, gId, delta = analyzeGetter(fl)
                if aScope == root.scope then
                    table.insert(getters, {
                        decl = st, fn = fl, arrId = aId,
                        argScope = gScope, argId = gId, delta = delta,
                    })
                end
            end
        end

        local arrDecl, getterInfo
        for _, g in ipairs(getters) do
            for _, a in ipairs(arrs) do
                if a.ids[1] == g.arrId then
                    arrDecl, getterInfo = a, g
                    break
                end
            end
            if arrDecl then break end
        end
        if not (arrDecl and getterInfo) then return 0 end

        local arrScope, arrId = root.scope, getterInfo.arrId
        local delta = getterInfo.delta

        ---------------------------------------------------------------- -- --
        -- 2) temukan statement rotasi & dekode (root statements yang merujuk ARR)
        ---------------------------------------------------------------- -- --
        local function referencesArr(st)
            local found = false
            local ok, err = pcall(function()
                visitast(Ast.TopNode(Ast.Block({ st }, root.scope)), function(node)
                    if isVarLike(node, arrScope, arrId) then found = true end
                    return nil
                end, nil)
            end)
            return found
        end

        local rotateStat, decodeStat
        for _, st in ipairs(root.statements) do
            if st ~= arrDecl and st ~= getterInfo.decl and referencesArr(st) then
                if st.kind == AstKind.ForInStatement and not rotateStat then
                    rotateStat = st
                elseif st.kind == AstKind.DoStatement and not decodeStat then
                    decodeStat = st
                end
            end
        end

        ---------------------------------------------------------------- -- --
        -- 3) sandbox: jalankan deklarasi array + rotasi + dekode
        ---------------------------------------------------------------- -- --
        local arrName = arrScope:getVariableName(arrId)
        local arrCode = unparseStatement(ctx, arrDecl, root.scope)
        local chunkParts = { arrCode }
        if rotateStat then
            table.insert(chunkParts, unparseStatement(ctx, rotateStat, root.scope))
        end
        if decodeStat then
            table.insert(chunkParts, unparseStatement(ctx, decodeStat, root.scope))
        end
        table.insert(chunkParts, "return " .. arrName)
        local chunk = table.concat(chunkParts, "\n")

        local results, err = ctx.sandboxRun(chunk)
        if not results or type(results[2]) ~= "table" then
            ctx.warn("ConstantArray: gagal mengevaluasi array (" ..
                tostring(err or "hasil bukan tabel") .. ") -- dilewati")
            return 0
        end
        local arr = results[2]

        ---------------------------------------------------------------- -- --
        -- 4) cari local wrapper functions di seluruh AST
        ---------------------------------------------------------------- -- --
        local getterScope, getterId = root.scope,
            (getterInfo.decl.ids and getterInfo.decl.ids[1]) or getterInfo.decl.id
        local wrappers = {}

        visitast(ast, nil, function(node)
            if node.kind == AstKind.LocalVariableDeclaration and #node.ids == 1
               and #node.expressions == 1
               and node.expressions[1].kind == AstKind.TableConstructorExpression then
                local tb = node.expressions[1]
                local map = {}
                local allOk = #tb.entries > 0
                for _, e in ipairs(tb.entries) do
                    if e.kind ~= AstKind.KeyedTableEntry
                       or e.key.kind ~= AstKind.StringExpression
                       or e.value.kind ~= AstKind.FunctionLiteralExpression then
                        allOk = false break
                    end
                    local fl = e.value
                    if #fl.body.statements ~= 1
                       or fl.body.statements[1].kind ~= AstKind.ReturnStatement
                       or #fl.body.statements[1].args ~= 1 then
                        allOk = false break
                    end
                    local call = fl.body.statements[1].args[1]
                    if call.kind ~= AstKind.FunctionCallExpression
                       or not isVarLike(call.base, getterScope, getterId) then
                        allOk = false break
                    end
                    local a = call.args[1]
                    if not (a.kind == AstKind.AddExpression or a.kind == AstKind.SubExpression)
                       or a.lhs.kind ~= AstKind.VariableExpression then
                        allOk = false break
                    end
                    local off = constNum(a.rhs)
                    if off == nil then allOk = false break end
                    local d = (a.kind == AstKind.AddExpression) and off or -off
                    local argPos
                    for i, arg in ipairs(fl.args) do
                        if arg.kind == AstKind.VariableExpression
                           and arg.scope == a.lhs.scope and arg.id == a.lhs.id then
                            argPos = i
                        end
                    end
                    if not argPos then allOk = false break end
                    map[e.key.value] = { argPos = argPos, off = d }
                end
                if allOk then
                    local key = tostring(node.scope) .. ":" .. node.ids[1]
                    wrappers[key] = { scope = node.scope, id = node.ids[1], map = map, decl = node }
                end
            end
            return nil
        end)

        ---------------------------------------------------------------- -- --
        -- 5) ganti pemanggilan getter/wrapper dengan literal
        ---------------------------------------------------------------- -- --
        local function valueToNode(v)
            if type(v) == "number" then return Ast.NumberExpression(v) end
            if type(v) == "string" then return Ast.StringExpression(v) end
            if type(v) == "boolean" then return Ast.BooleanExpression(v) end
            return nil
        end

        local function lookup(idx)
            local ok, v = pcall(function() return arr[idx] end)
            if ok then return v end
            return nil
        end

        visitast(ast, nil, function(node)
            if node.kind ~= AstKind.FunctionCallExpression then return nil end
            local base, args = node.base, node.args
            -- GETTER(n)
            if isVarLike(base, getterScope, getterId) and #args == 1 then
                local n = constNum(args[1])
                if n then
                    local v = lookup(n + delta)
                    if v ~= nil then
                        count = count + 1
                        return valueToNode(v)
                    end
                end
                return nil
            end
            -- W["name"](args...)
            if base.kind == AstKind.IndexExpression
               and base.index.kind == AstKind.StringExpression
               and base.base.kind == AstKind.VariableExpression then
                local key = tostring(base.base.scope) .. ":" .. base.base.id
                local w = wrappers[key]
                if w then
                    local info = w.map[base.index.value]
                    if info and #args >= info.argPos then
                        local n = constNum(args[info.argPos])
                        if n then
                            local v = lookup(n + info.off + delta)
                            if v ~= nil then
                                count = count + 1
                                return valueToNode(v)
                            end
                        end
                    end
                end
            end
            return nil
        end)

        ---------------------------------------------------------------- -- --
        -- 6) buang statement injeksi bila aman
        ---------------------------------------------------------------- -- --
        local removeSet = {}
        local function addRemove(st) removeSet[st] = true end
        addRemove(arrDecl); addRemove(getterInfo.decl)
        if rotateStat then addRemove(rotateStat) end
        if decodeStat then addRemove(decodeStat) end
        for _, w in pairs(wrappers) do addRemove(w.decl) end

        local ownStmts = { arrDecl, getterInfo.decl, rotateStat, decodeStat }
        for _, w in pairs(wrappers) do table.insert(ownStmts, w.decl) end

        local function refsOutside(scope, id)
            local total, own = 0, 0
            visitast(ast, function(node)
                if isVarLike(node, scope, id) then total = total + 1 end
                return nil
            end, nil)
            for _, st in ipairs(ownStmts) do
                if st then
                    pcall(function()
                        visitast(Ast.TopNode(Ast.Block({ st }, root.scope)), function(node)
                            if isVarLike(node, scope, id) then own = own + 1 end
                            return nil
                        end, nil)
                    end)
                end
            end
            return (total - own) == 0
        end

        local okRemove = refsOutside(getterScope, getterId)
        if okRemove then
            for _, w in pairs(wrappers) do
                if not refsOutside(w.scope, w.id) then
                    -- wrapper tidak lagi direferensikan
                else
                    okRemove = false
                end
            end
        end

        if okRemove then
            local out = {}
            for _, st in ipairs(root.statements) do
                if not removeSet[st] then table.insert(out, st) end
            end
            root.statements = out
        else
            ctx.warn("ConstantArray: masih ada referensi getter/wrapper -- struktur injeksi dibiarkan")
        end

        ctx.markStep("ConstantArray")
        ctx.report.constants_recovered = ctx.report.constants_recovered + count
        return count
    end,
}
]==]
FILES["passes.inline"] = [==[-- ============================================================================
-- pass: inline -- inline variabel sementara (untuk output VM)
--
-- Setelah devirtualisasi VM, banyak statement register sederhana dalam satu
-- blok:
--   R5 = R3 * 9
--   R6 = R5 + 24299583597617
--   R7 = R6 % 35184372088832
-- Pass ini menginline variabel yang (a) didefinisikan tepat 1x di seluruh
-- AST, (b) dibaca tepat 1x di seluruh AST, (c) didefinisikan & dibaca di
-- blok yang sama dengan definisi sebelum pemakaian, (d) rhs-nya murni
-- (tanpa call/vararg/closure). Hasil:
--   R7 = (R3 * 9 + 24299583597617) % 35184372088832
-- Pembatasan same-block menjaga semantik (tidak ada inline lintas blok yang
-- bisa membaca nilai stale register).
-- ============================================================================

local Ast = require("prometheus.ast")
local visitast = require("prometheus.visitast")
local AstKind = Ast.AstKind

local function isVarExp(node)
    return node ~= nil and node.kind == AstKind.VariableExpression
end

local function keyOf(scope, id) return tostring(scope) .. ":" .. id end

-- ekspresi murni: tanpa call/vararg/fungsi literal
local function isPure(node)
    if node == nil then return false end
    local k = node.kind
    if k == AstKind.NumberExpression or k == AstKind.StringExpression
        or k == AstKind.BooleanExpression or k == AstKind.NilExpression
        or k == AstKind.VariableExpression then
        return true
    end
    if k == AstKind.VarargExpression then return false end
    if k == AstKind.FunctionLiteralExpression then return false end
    if k == AstKind.FunctionCallExpression or k == AstKind.PassSelfFunctionCallExpression then
        return false
    end
    if node.lhs then return isPure(node.lhs) and isPure(node.rhs) end
    if k == AstKind.NotExpression or k == AstKind.NegateExpression
       or k == AstKind.LenExpression then
        return isPure(node.rhs)
    end
    if k == AstKind.IndexExpression then
        return isPure(node.base) and isPure(node.index)
    end
    if k == AstKind.TableConstructorExpression then
        for _, e in ipairs(node.entries) do
            if not isPure(e.value) then return false end
            if e.key and not isPure(e.key) then return false end
        end
        return true
    end
    return false
end

-- hitung global def & use
local function globalCounts(ctx, ast)
    local defs, uses = {}, {}
    visitast(ast, function(node)
        if node.kind == AstKind.Block then
            for _, st in ipairs(node.statements) do
                if st.kind == AstKind.AssignmentStatement then
                    for _, lhs in ipairs(st.lhs) do
                        if lhs.kind == AstKind.AssignmentVariable then
                            local k = keyOf(lhs.scope, lhs.id)
                            defs[k] = (defs[k] or 0) + 1
                        end
                    end
                elseif st.kind == AstKind.LocalVariableDeclaration then
                    for i, id in ipairs(st.ids) do
                        -- deklarasi tanpa nilai (local x) bukan definisi
                        if st.expressions[i] ~= nil then
                            local k = keyOf(st.scope, id)
                            defs[k] = (defs[k] or 0) + 1
                        end
                    end
                end
            end
        end
        return nil
    end, function(node)
        if node.kind == AstKind.VariableExpression then
            local k = keyOf(node.scope, node.id)
            uses[k] = (uses[k] or 0) + 1
        end
        return nil
    end)
    return defs, uses
end

-- ekstrak definisi dari statement (AssignmentVariable / LocalVariableDeclaration)
-- kembalikan daftar { key =, rhs =, isLocal =, i = }
local function stmtDefs(st)
    local out = {}
    if st.kind == AstKind.AssignmentStatement then
        for i, lhs in ipairs(st.lhs) do
            if lhs.kind == AstKind.AssignmentVariable then
                table.insert(out, {
                    key = keyOf(lhs.scope, lhs.id), rhs = st.rhs[i],
                    isLocal = false, i = i,
                })
            end
        end
    elseif st.kind == AstKind.LocalVariableDeclaration then
        for i, id in ipairs(st.ids) do
            table.insert(out, {
                key = keyOf(st.scope, id), rhs = st.expressions[i],
                isLocal = true, i = i,
            })
        end
    end
    return out
end

return {
    apply = function(ctx, ast)
        local total = 0
        for iter = 1, 40 do
            local gdefs, guses = globalCounts(ctx, ast)
            local replaced = 0

            -- proses per block
            visitast(ast, function(node)
                if node.kind ~= AstKind.Block then return nil end

                -- kumpulkan kandidat def dalam blok ini
                local candidates = {}  -- key -> {stmtIndex, rhs, isLocal, i}
                for si, st in ipairs(node.statements) do
                    for _, d in ipairs(stmtDefs(st)) do
                        if (gdefs[d.key] or 0) == 1 and (guses[d.key] or 0) == 1
                           and d.rhs ~= nil and d.rhs.kind ~= AstKind.NilExpression
                           and isPure(d.rhs) then
                            candidates[d.key] = {
                                stmtIndex = si, rhs = d.rhs,
                                isLocal = d.isLocal, i = d.i, stmt = st,
                            }
                        end
                    end
                end
                if next(candidates) == nil then return nil end

                -- temukan pemakaian (setelah def, di blok yang sama,
                -- di luar function literal)
                local function findUse(si, st)
                    local found = nil
                    local function scan(expr)
                        if expr == nil or expr.kind == AstKind.FunctionLiteralExpression then
                            return
                        end
                        if isVarExp(expr) then
                            local k = keyOf(expr.scope, expr.id)
                            if candidates[k] and candidates[k].stmtIndex <= si then
                                if found == nil then found = { key = k, si = si } end
                            end
                        end
                        if expr.lhs then
                            scan(expr.lhs)
                            scan(expr.rhs)
                        elseif expr.rhs then
                            scan(expr.rhs)
                        end
                        if expr.base then scan(expr.base) end
                        if expr.index then scan(expr.index) end
                        if expr.args then
                            for _, a in ipairs(expr.args) do scan(a) end
                        end
                        if expr.entries then
                            for _, e in ipairs(expr.entries) do
                                if e.key then scan(e.key) end
                                scan(e.value)
                            end
                        end
                    end
                    -- scan sesuai jenis statement
                    if st.kind == AstKind.ReturnStatement then
                        for _, a in ipairs(st.args) do scan(a) end
                    elseif st.kind == AstKind.FunctionCallStatement
                        or st.kind == AstKind.PassSelfFunctionCallStatement then
                        scan(st.base)
                        for _, a in ipairs(st.args) do scan(a) end
                    elseif st.kind == AstKind.AssignmentStatement then
                        for _, l in ipairs(st.lhs) do
                            if l.kind == AstKind.AssignmentIndexing then
                                scan(l.base); scan(l.index)
                            end
                        end
                        for _, r in ipairs(st.rhs) do scan(r) end
                    elseif st.kind == AstKind.LocalVariableDeclaration then
                        for _, e in ipairs(st.expressions) do scan(e) end
                    elseif st.kind == AstKind.WhileStatement then
                        scan(st.condition)
                    elseif st.kind == AstKind.RepeatStatement then
                        scan(st.condition)
                    elseif st.kind == AstKind.IfStatement then
                        scan(st.condition)
                        -- kondisi elseif
                        for _, eif in ipairs(st.elseifs or {}) do scan(eif.condition) end
                    elseif st.kind == AstKind.ForStatement then
                        scan(st.initialValue); scan(st.finalValue); scan(st.incrementBy)
                    elseif st.kind == AstKind.ForInStatement then
                        for _, e in ipairs(st.expressions) do scan(e) end
                    end
                    return found
                end

                local replaceMap = {}  -- key -> rhs
                local defStmts = {}    -- statement yang akan dibuang pasangannya
                for si, st in ipairs(node.statements) do
                    local u = findUse(si, st)
                    if u then
                        local c = candidates[u.key]
                        -- hindari def & use dalam statement yang sama
                        if c.stmt ~= st then
                            replaceMap[u.key] = c.rhs
                            defStmts[c.stmt] = true
                            replaced = replaced + 1
                        end
                    end
                end

                -- terapkan penggantian per statement
                if next(replaceMap) then
                    local function replaceIn(expr)
                        if expr == nil then return expr end
                        if isVarExp(expr) then
                            local k = keyOf(expr.scope, expr.id)
                            if replaceMap[k] then return replaceMap[k] end
                            return expr
                        end
                        if expr.lhs then
                            expr.lhs = replaceIn(expr.lhs)
                            expr.rhs = replaceIn(expr.rhs)
                        elseif expr.rhs then
                            expr.rhs = replaceIn(expr.rhs)
                        end
                        if expr.base then expr.base = replaceIn(expr.base) end
                        if expr.index then expr.index = replaceIn(expr.index) end
                        if expr.args then
                            for i, a in ipairs(expr.args) do
                                expr.args[i] = replaceIn(a)
                            end
                        end
                        if expr.entries then
                            for _, e in ipairs(expr.entries) do
                                if e.key then e.key = replaceIn(e.key) end
                                e.value = replaceIn(e.value)
                            end
                        end
                        if expr.condition then expr.condition = replaceIn(expr.condition) end
                        return expr
                    end
                    for si, st in ipairs(node.statements) do
                        if st.kind == AstKind.ReturnStatement then
                            for i, a in ipairs(st.args) do st.args[i] = replaceIn(a) end
                        elseif st.kind == AstKind.FunctionCallStatement
                            or st.kind == AstKind.PassSelfFunctionCallStatement then
                            st.base = replaceIn(st.base)
                            for i, a in ipairs(st.args) do st.args[i] = replaceIn(a) end
                        elseif st.kind == AstKind.AssignmentStatement then
                            for i, l in ipairs(st.lhs) do
                                if l.kind == AstKind.AssignmentIndexing then
                                    l.base = replaceIn(l.base)
                                    l.index = replaceIn(l.index)
                                end
                            end
                            for i, r in ipairs(st.rhs) do st.rhs[i] = replaceIn(r) end
                        elseif st.kind == AstKind.LocalVariableDeclaration then
                            for i, e in ipairs(st.expressions) do
                                st.expressions[i] = replaceIn(e)
                            end
                        elseif st.kind == AstKind.WhileStatement then
                            st.condition = replaceIn(st.condition)
                        elseif st.kind == AstKind.RepeatStatement then
                            st.condition = replaceIn(st.condition)
                        elseif st.kind == AstKind.IfStatement then
                            st.condition = replaceIn(st.condition)
                        elseif st.kind == AstKind.ForStatement then
                            st.initialValue = replaceIn(st.initialValue)
                            st.finalValue = replaceIn(st.finalValue)
                            st.incrementBy = replaceIn(st.incrementBy)
                        elseif st.kind == AstKind.ForInStatement then
                            for i, e in ipairs(st.expressions) do
                                st.expressions[i] = replaceIn(e)
                            end
                        end
                    end

                    -- buang definisi yang sudah diinline
                    local out = {}
                    for _, st in ipairs(node.statements) do
                        if defStmts[st] then
                            local defs = stmtDefs(st)
                            local dropSet = {}
                            for _, d in ipairs(defs) do
                                if replaceMap[d.key] then dropSet[d.i] = true end
                            end
                            if st.kind == AstKind.AssignmentStatement then
                                local lhs, rhs = {}, {}
                                for i = 1, #st.lhs do
                                    if not dropSet[i] then
                                        table.insert(lhs, st.lhs[i])
                                        table.insert(rhs, st.rhs[i])
                                    end
                                end
                                if #lhs > 0 then
                                    table.insert(out, Ast.AssignmentStatement(lhs, rhs))
                                end
                            else
                                local ids, exprs = {}, {}
                                for i = 1, #st.ids do
                                    if not dropSet[i] then
                                        table.insert(ids, st.ids[i])
                                        table.insert(exprs, st.expressions[i] or Ast.NilExpression())
                                    end
                                end
                                if #ids > 0 then
                                    table.insert(out, Ast.LocalVariableDeclaration(st.scope, ids, exprs))
                                end
                            end
                        else
                            table.insert(out, st)
                        end
                    end
                    node.statements = out
                end
                return nil
            end, nil)

            total = total + replaced
            if replaced == 0 then break end
        end
        return total
    end,
}
]==]
FILES["passes.unwrap"] = [==[-- ============================================================================
-- pass: unwrap -- membalikkan WrapInFunction
--
-- WrapInFunction membungkus seluruh script menjadi:
--   return (function(...) <body> end)(...)
-- Pass ini menelorkan body-nya kembali ke level atas. Diulang untuk
-- Iterations > 1 (nesting).
-- ============================================================================

local Ast = require("prometheus.ast")
local AstKind = Ast.AstKind

local function unwrapOnce(ctx, ast)
    local body = ast.body
    if #body.statements ~= 1 then return 0 end
    local ret = body.statements[1]
    if ret.kind ~= AstKind.ReturnStatement or #ret.args ~= 1 then return 0 end
    local call = ret.args[1]
    if call.kind ~= AstKind.FunctionCallExpression then return 0 end
    local base = call.base
    if base.kind ~= AstKind.FunctionLiteralExpression then return 0 end
    -- hanya pola khas WrapInFunction: argumen fungsi = {...} saja, dan
    -- argumen pemanggilan = {...} saja
    if #base.args ~= 1 or base.args[1].kind ~= AstKind.VarargExpression then return 0 end
    if #call.args ~= 1 or call.args[1].kind ~= AstKind.VarargExpression then return 0 end

    local inner = base.body
    -- sambungkan kembali rantai scope agar referensi tetap valid
    pcall(function()
        if inner.scope and body.scope and body.scope.parentScope then
            inner.scope:setParent(body.scope.parentScope)
        end
    end)
    ast.body = inner
    return 1
end

return {
    apply = function(ctx, ast)
        local total = 0
        for i = 1, 16 do
            local n = unwrapOnce(ctx, ast)
            total = total + n
            if n == 0 then break end
        end
        return total
    end,
}
]==]
FILES["passes.vm"] = [==[-- ============================================================================
-- pass: vm -- devirtualisasi Vmify
--
-- Vmify mengompilasi seluruh script menjadi bytecode untuk VM kustom:
--   return (function(env, unpack, newproxy, setmt, getmt, select, arg,
--                    CONTAINER, CLOSURE..., UPVALS, ...)
--     CONTAINER = function(pos, args, upvals, proxy)
--       local RET, R1..Rn
--       while pos do
--         <dispatch tree: if pos < mid then ... else ... end>
--       end
--       pos = #proxy
--       return unpack(RET)
--     end
--     ...
--     return CLOSURE(startBlockId, {})(unpack(arg))
--   end)(getfenv and getfenv() or _ENV, ...)
--
-- Setiap "blok" bytecode adalah cabang daun pada dispatch tree; blok berisi
-- statement register biasa. Lompatan antar blok = assignment `pos = <id>`.
--
-- Pass ini:
--   1. mengenali wrapper VM di AST (root atau bersarang untuk preset Strong),
--   2. memetakan peran setiap variabel machinery,
--   3. mengekstrak semua blok + CFG (penerus tiap blok),
--   4. menetralkan Anti-Tamper di level VM (pin register "valid" ke true,
--      stub debug.sethook/getinfo/... agar anti-beautify tidak menembak),
--   5. membuang blok yang tidak terjangkau,
--   6. menyusun ulang program terbaca: runtime closure verbatim + satu fungsi
--      VM dengan dispatch `if pos == ID then ... end` per blok.
-- ============================================================================

local Ast = require("prometheus.ast")
local Scope = require("prometheus.scope")
local visitast = require("prometheus.visitast")
local AstKind = Ast.AstKind

local M = {}
local DEBUGVM = os.getenv("DEBUGVM") == "1"

local function newScope(parent)
    return Scope:new(parent)
end

local function isVarExp(node)
    return node ~= nil and node.kind == AstKind.VariableExpression
end

local function isNum(node, v)
    return node ~= nil and node.kind == AstKind.NumberExpression
        and (v == nil or node.value == v)
end

local function setVarName(scope, id, name)
    local old = scope:getVariableName(id)
    if old == name then return end
    local candidate = name
    local n = 1
    while scope.variablesLookup[candidate] ~= nil
          and scope.variablesLookup[candidate] ~= id do
        n = n + 1
        candidate = name .. "_" .. n
    end
    if old and scope.variablesLookup[old] == id then
        scope.variablesLookup[old] = nil
    end
    scope.variables[id] = candidate
    scope.variablesLookup[candidate] = id
end

local function varKey(scope, id) return tostring(scope) .. ":" .. id end

-- -------------------------------------------------------------- deteksi ----
-- apakah FunctionLiteral ini adalah wrapper VM?
local function analyzeWrapper(fn)
    if fn.kind ~= AstKind.FunctionLiteralExpression then return nil end
    if #fn.args < 8 then return nil end
    local body = fn.body
    local multiAssign
    for _, st in ipairs(body.statements) do
        if st.kind == AstKind.AssignmentStatement and #st.lhs >= 4
           and #st.lhs == #st.rhs then
            multiAssign = st
        end
    end
    if not multiAssign then return nil end

    local containerRhs
    for _, r in ipairs(multiAssign.rhs) do
        if r.kind == AstKind.FunctionLiteralExpression and #r.args == 4 then
            containerRhs = r
        end
    end
    if not containerRhs then return nil end

    local last = body.statements[#body.statements]
    if last.kind ~= AstKind.ReturnStatement or #last.args ~= 1 then return nil end
    local outerCall = last.args[1]
    if outerCall.kind ~= AstKind.FunctionCallExpression then return nil end
    local innerCall = outerCall.base
    if innerCall.kind ~= AstKind.FunctionCallExpression
       or innerCall.base.kind ~= AstKind.VariableExpression
       or #innerCall.args ~= 2
       or not isNum(innerCall.args[1])
       or innerCall.args[2].kind ~= AstKind.TableConstructorExpression then
        return nil
    end

    return {
        fn = fn,
        multiAssign = multiAssign,
        container = containerRhs,
        startId = innerCall.args[1].value,
        entries = innerCall.args[2],
        entryVar = { scope = innerCall.base.scope, id = innerCall.base.id },
        outerCall = outerCall,
    }
end

-- cari wrapper VM: (a) return IIFE di root block, (b) nested di mana pun
local function findWrapper(ctx, ast)
    local root = ast.body
    local best
    for _, st in ipairs(root.statements) do
        if st.kind == AstKind.ReturnStatement and #st.args == 1 then
            local call = st.args[1]
            if call.kind == AstKind.FunctionCallExpression
               and call.base.kind == AstKind.FunctionLiteralExpression then
                local w = analyzeWrapper(call.base)
                if w then
                    w.location = { type = "rootReturn", stmt = st, block = root }
                    w.bootstrapArgs = call.args
                    return w
                end
            end
        end
    end
    -- nested
    visitast(ast, function(node)
        if best then return nil end
        if node.kind == AstKind.FunctionLiteralExpression then
            local w = analyzeWrapper(node)
            if w then best = w end
        end
        return nil
    end, nil)
    if best then
        -- cari statement return yang membungkusnya
        local host
        visitast(ast, function(node)
            if node.kind == AstKind.ReturnStatement and #node.args == 1
               and node.args[1].kind == AstKind.FunctionCallExpression
               and node.args[1].base == best.fn then
                host = node
            end
            return nil
        end, nil)
        best.location = { type = "nestedReturn", stmt = host }
        if host then
            best.bootstrapArgs = host.args[1].args
        end
    end
    return best
end

-- ------------------------------------------------------- pemetaan peran ----
local function mapRoles(w)
    local roles = {}
    local ma = w.multiAssign
    for i = 1, #ma.lhs do
        local lhs, rhs = ma.lhs[i], ma.rhs[i]
        if lhs.kind ~= AstKind.AssignmentVariable then return nil end
        local role = "unknown"
        if rhs.kind == AstKind.FunctionLiteralExpression then
            if #rhs.args == 4 then
                role = "container"
            elseif #rhs.args == 0 then
                role = "allocUpval"
            elseif #rhs.args == 1 then
                local st1 = rhs.body.statements[1]
                if st1 and st1.kind == AstKind.ForStatement then
                    role = "proxyFunc"
                elseif st1 and st1.kind == AstKind.WhileStatement then
                    role = "gcFunc"
                else
                    role = "freeUpval"
                end
            else
                role = "closure" .. #rhs.args
            end
        elseif rhs.kind == AstKind.TableConstructorExpression and #rhs.entries == 0 then
            role = "emptyTable"
        elseif isNum(rhs, 0) then
            role = "curUpvalId"
        end
        table.insert(roles, {
            var = { scope = lhs.scope, id = lhs.id },
            rhs = rhs, role = role,
        })
    end
    return roles
end

-- ------------------------------------------------- ekstraksi blok & CFG ----
local function collectLeaves(containerBody, posVar)
    local leaves = {}
    local aborted = false

    local function isPos(node)
        return isVarExp(node) and node.scope == posVar.scope and node.id == posVar.id
    end

    -- kondisi dispatch: pos < b | b > pos | pos > b
    -- kembalikan { bound=b, lessOnTrue=true/false } atau nil
    local function cmpInfo(cond)
        if cond == nil then return nil end
        if cond.kind == AstKind.LessThanExpression then
            if isPos(cond.lhs) and isNum(cond.rhs) then
                return { bound = cond.rhs.value, lessOnTrue = true }
            end
        elseif cond.kind == AstKind.GreaterThanExpression then
            if isNum(cond.lhs) and isPos(cond.rhs) then
                return { bound = cond.lhs.value, lessOnTrue = true }
            end
            if isPos(cond.lhs) and isNum(cond.rhs) then
                return { bound = cond.rhs.value, lessOnTrue = false }
            end
        end
        return nil
    end

    local function walk(node, lo, hi)
        if aborted then return end
        if node.kind == AstKind.Block then
            if #node.statements == 1 and node.statements[1].kind == AstKind.IfStatement then
                walk(node.statements[1], lo, hi)
            else
                table.insert(leaves, { block = node, lo = lo, hi = hi })
            end
            return
        end
        if node.kind == AstKind.IfStatement then
            local branches = {}
            -- akumulasi kondisi negatif sepanjang rantai if/elseif/else
            local pendingNeg = {}
            local function addBranch(cond, body)
                local lo2, hi2 = lo, hi
                if cond ~= nil then
                    local ci = cmpInfo(cond)
                    if not ci then aborted = true return end
                    if ci.lessOnTrue then
                        lo2, hi2 = lo, math.min(hi, ci.bound)
                    else
                        lo2, hi2 = math.max(lo, ci.bound), hi
                    end
                end
                table.insert(branches, { lo = lo2, hi = hi2, body = body })
            end
            addBranch(node.condition, node.body)
            for _, eif in ipairs(node.elseifs or {}) do
                -- kondisi sebelumnya salah: rentang dipersempit dari sisi lain
                local prev = cmpInfo(#pendingNeg == 0 and node.condition
                    or pendingNeg[#pendingNeg])
                if prev then
                    if prev.lessOnTrue then
                        lo = math.max(lo, prev.bound)
                    else
                        hi = math.min(hi, prev.bound)
                    end
                end
                table.insert(pendingNeg, eif.condition)
                addBranch(eif.condition, eif.body)
            end
            if node.elsebody then
                local prev = cmpInfo(#pendingNeg == 0 and node.condition
                    or pendingNeg[#pendingNeg])
                if prev then
                    if prev.lessOnTrue then
                        lo = math.max(lo, prev.bound)
                    else
                        hi = math.min(hi, prev.bound)
                    end
                end
                addBranch(nil, node.elsebody)
            end
            for _, b in ipairs(branches) do
                walk(b.body, b.lo, b.hi)
            end
            return
        end
        aborted = true
    end

    local whileStat
    for _, st in ipairs(containerBody.statements) do
        if st.kind == AstKind.WhileStatement then whileStat = st end
    end
    if not whileStat then return nil end

    walk(whileStat.body, -math.huge, math.huge)
    if DEBUGVM then
        for i, leaf in ipairs(leaves) do
            print("DBG-leaf", i, string.format("lo=%s hi=%s", tostring(leaf.lo), tostring(leaf.hi)), "stmts=" .. #leaf.block.statements)
        end
    end
    if aborted then return nil end
    return { leaves = leaves, whileStat = whileStat }
end

-- ------------------------------------------------------ stub Anti-Tamper ---
local function makeStub(name, parentScope)
    local s = Scope:new(parentScope)
    if name == "sethook" then
        return Ast.FunctionLiteralExpression({}, Ast.Block({}, s))
    elseif name == "getinfo" then
        local a = s:addVariable()
        return Ast.FunctionLiteralExpression({ Ast.VariableExpression(s, a) },
            Ast.Block({ Ast.ReturnStatement({
                Ast.TableConstructorExpression({
                    Ast.KeyedTableEntry(Ast.StringExpression("what"), Ast.StringExpression("C")),
                }) }) }, s))
    elseif name == "getupvalue" or name == "dump" then
        return Ast.FunctionLiteralExpression({}, Ast.Block({
            Ast.ReturnStatement({ Ast.NilExpression() }) }, s))
    elseif name == "traceback" then
        local a = s:addVariable()
        return Ast.FunctionLiteralExpression({ Ast.VariableExpression(s, a) },
            Ast.Block({ Ast.ReturnStatement({
                Ast.StrCatExpression(Ast.VariableExpression(s, a), Ast.StringExpression("\\n"))
            }) }, s))
    end
    return nil
end

local function stubDebugGlobals(leaves, envVar)
    local names = { "sethook", "getinfo", "getupvalue", "dump", "traceback" }
    local count = 0
    for _, leaf in ipairs(leaves) do
        visitast(Ast.TopNode(leaf.block), nil, function(node)
            if node.kind == AstKind.IndexExpression
               and isVarExp(node.base)
               and node.base.scope == envVar.scope and node.base.id == envVar.id
               and node.index.kind == AstKind.StringExpression then
                local v = node.index.value
                for _, n in ipairs(names) do
                    if v == n then
                        count = count + 1
                        return makeStub(n, envVar.scope)
                    end
                end
                if v == "debug" then
                    count = count + 1
                    local entries = {}
                    for _, n in ipairs(names) do
                        table.insert(entries, Ast.KeyedTableEntry(
                            Ast.StringExpression(n), makeStub(n, envVar.scope)))
                    end
                    return Ast.TableConstructorExpression(entries)
                end
            end
            return nil
        end)
    end
    return count
end

local function analyzeLeaf(leaf, posVar, retVar, envVar)
    -- hasil: edges = { {target=, dead=} }, condEdges = { {cond=, target=, falseTarget=, dead=} }
    local edges, condEdges, returns, halt = {}, {}, 0, false

    local function regKey(node) return tostring(node.scope) .. ":" .. node.id end
    local function isPosW(node)
        return node ~= nil
            and (node.kind == AstKind.VariableExpression
                 or node.kind == AstKind.AssignmentVariable)
            and node.scope == posVar.scope and node.id == posVar.id
    end
    local known = {}  -- regKey -> konstanta boolean/number terakhir
    if leaf.ownId then
        known[tostring(posVar.scope) .. ":" .. posVar.id] = leaf.ownId
    end

    local function resolve(node)
        if node == nil then return nil end
        if isNum(node) then return node.value end
        if node.kind == AstKind.BooleanExpression then return node.value and 1 or 0 end
        if isVarExp(node) then return known[regKey(node)] end
        return nil
    end

    local posNumWrites = {}
    local function stmtReadsPos(st)
        local found = false
        local function scan(node)
            if node == nil or type(node) ~= "table" then return end
            if isPosW(node) then found = true end
            if node.kind == AstKind.FunctionLiteralExpression then return end
            pcall(function()
                if node.lhs then scan(node.lhs) scan(node.rhs)
                elseif node.rhs then scan(node.rhs) end
                if node.base then scan(node.base) end
                if node.index then scan(node.index) end
                if node.args then for _, a in ipairs(node.args) do scan(a) end end
                if node.entries then
                    for _, e in ipairs(node.entries) do
                        if e.key then scan(e.key) end
                        scan(e.value)
                    end
                end
            end)
        end
        if st.kind == AstKind.AssignmentStatement then
            for _, r in ipairs(st.rhs) do scan(r) end
            for _, l in ipairs(st.lhs) do
                if l.kind == AstKind.AssignmentIndexing then scan(l.base); scan(l.index) end
            end
        elseif st.kind == AstKind.ReturnStatement then
            for _, r in ipairs(st.args) do scan(r) end
        elseif st.kind == AstKind.FunctionCallStatement
            or st.kind == AstKind.PassSelfFunctionCallStatement then
            scan(st.base)
            for _, r in ipairs(st.args) do scan(r) end
        elseif st.kind == AstKind.IfStatement then
            scan(st.condition)
        elseif st.kind == AstKind.WhileStatement then
            scan(st.condition)
        elseif st.kind == AstKind.RepeatStatement then
            scan(st.condition)
        elseif st.kind == AstKind.LocalVariableDeclaration then
            for _, r in ipairs(st.expressions) do scan(r) end
        elseif st.kind == AstKind.ForStatement then
            scan(st.initialValue); scan(st.finalValue); scan(st.incrementBy)
        elseif st.kind == AstKind.ForInStatement then
            for _, r in ipairs(st.expressions) do scan(r) end
        end
        return found
    end

    local pending = nil  -- {cond=, trueVal=, condKnown=} dispatch terpecah

    for si, st in ipairs(leaf.block.statements) do
        if st.kind == AstKind.AssignmentStatement then
            for i, lhs in ipairs(st.lhs) do
                if lhs.kind == AstKind.AssignmentVariable then
                    local lkey = regKey(lhs)
                    local r = st.rhs[i]
                    if isPosW(lhs) then
                        local oldKnown = known[lkey]
                        known[lkey] = nil
                        if isNum(r) then
                            known[lkey] = r.value -- temp-load number
                            table.insert(posNumWrites, { si = si, value = r.value })
                        elseif r.kind == AstKind.OrExpression
                               and r.lhs.kind == AstKind.AndExpression
                               and isNum(r.rhs) and isNum(r.lhs.rhs) then
                            -- dispatch utuh: pos = (cond and T) or F
                            local cond, tv, fv = r.lhs.lhs, r.lhs.rhs.value, r.rhs.value
                            local ck = isVarExp(cond) and regKey(cond) or nil
                            -- kondisi membaca nilai pos SEBELUM penulisan ini
                            local cv = ck and (ck == lkey and oldKnown or known[ck]) or nil
                            table.insert(condEdges, {
                                cond = cond, target = tv, falseTarget = fv,
                                condKnown = cv, -- 1 = true selalu, 0 = false selalu
                            })
                            pending = nil
                        elseif r.kind == AstKind.AndExpression then
                            local tv = resolve(r.rhs)
                            local ck = isVarExp(r.lhs) and regKey(r.lhs) or nil
                            if tv then
                                pending = {
                                    cond = r.lhs, trueVal = tv,
                                    condKnown = ck and known[ck] or nil,
                                }
                            end
                        elseif r.kind == AstKind.OrExpression
                               and isVarExp(r.lhs) and isPosW(r.lhs) then
                            local fv = resolve(r.rhs)
                            if pending and fv then
                                table.insert(condEdges, {
                                    cond = pending.cond, target = pending.trueVal,
                                    falseTarget = fv, condKnown = pending.condKnown,
                                })
                            end
                            pending = nil
                        elseif r.kind == AstKind.BooleanExpression then
                            -- temp-load boolean (mis. kondisi while true)
                            known[lkey] = r.value and 1 or 0
                            pending = nil
                        elseif r.kind == AstKind.NilExpression then
                            halt = true
                            pending = nil
                        elseif r.kind == AstKind.IndexExpression
                               and isVarExp(r.base) and r.base.scope == envVar.scope
                               and r.base.id == envVar.id then
                            halt = true
                            pending = nil
                        else
                            pending = nil
                        end
                    else
                        local v = resolve(r)
                        if r and (r.kind == AstKind.NumberExpression
                                  or r.kind == AstKind.BooleanExpression) then
                            known[lkey] = v
                        else
                            known[lkey] = nil
                        end
                        if lhs.scope == retVar.scope and lhs.id == retVar.id
                           and r and r.kind == AstKind.TableConstructorExpression then
                            returns = returns + 1
                        end
                    end
                end
            end
        end
    end

    for wi, w in ipairs(posNumWrites) do
        local nextWriteSi = math.huge
        for j = wi + 1, #posNumWrites do
            if posNumWrites[j].si > w.si then
                nextWriteSi = posNumWrites[j].si
                break
            end
        end
        local isTemp = false
        for sj = w.si + 1, math.min(nextWriteSi, #leaf.block.statements) do
            local st2 = leaf.block.statements[sj]
            if st2 and stmtReadsPos(st2) then
                isTemp = true
                break
            end
        end
        if not isTemp then
            table.insert(edges, { target = w.value, dead = false })
        end
    end

    -- tandai edge mati berdasarkan kondisi yang diketahui konstanta
    for _, ce in ipairs(condEdges) do
        if ce.condKnown == 1 then
            -- kondisi selalu true -> cabang false mati
            table.insert(edges, { target = ce.falseTarget, dead = true })
        elseif ce.condKnown == 0 then
            -- kondisi selalu false -> cabang true mati
            table.insert(edges, { target = ce.target, dead = true })
        else
            table.insert(edges, { target = ce.falseTarget, dead = false })
        end
    end

    return { edges = edges, condEdges = condEdges, returns = returns, halt = halt }
end

-- ------------------------------------------------ netralkan Anti-Tamper ---
-- pin register "valid": register yang di-assign literal boolean >= 2 kali,
-- tidak dibaca dalam konteks berbahaya (call/tabel/index/aritmetika),
-- lalu semua pembacaannya dipaksa true dan penulisannya di-null-kan.
local function pinValidityRegisters(leaves)
    local function key(scope, id) return tostring(scope) .. ":" .. id end

    local boolAssigns, allReads = {}, {}
    local pureRhs = {}

    local function isCallFree(node)
        if node == nil then return true end
        local k = node.kind
        if k == AstKind.FunctionCallExpression
           or k == AstKind.PassSelfFunctionCallExpression
           or k == AstKind.VarargExpression then
            return false
        end
        local ok = true
        pcall(function()
            if node.lhs then ok = isCallFree(node.lhs) and isCallFree(node.rhs)
            elseif node.rhs then ok = isCallFree(node.rhs) end
            if ok and node.base then ok = isCallFree(node.base) end
            if ok and node.index then ok = isCallFree(node.index) end
            if ok and node.args then
                for _, a in ipairs(node.args) do ok = ok and isCallFree(a) end
            end
            if ok and node.entries then
                for _, e in ipairs(node.entries) do
                    ok = ok and isCallFree(e.value)
                end
            end
        end)
        return ok
    end

    for _, leaf in ipairs(leaves) do
        visitast(Ast.TopNode(leaf.block), nil, function(node)
            if node.kind == AstKind.VariableExpression then
                local k = key(node.scope, node.id)
                allReads[k] = allReads[k] or {}
                table.insert(allReads[k], node)
            end
            return nil
        end)
        for _, st in ipairs(leaf.block.statements) do
            if st.kind == AstKind.AssignmentStatement then
                for i, lhs in ipairs(st.lhs) do
                    if lhs.kind == AstKind.AssignmentVariable then
                        local r = st.rhs[i]
                        local k = key(lhs.scope, lhs.id)
                        if r and r.kind == AstKind.BooleanExpression then
                            boolAssigns[k] = (boolAssigns[k] or 0) + 1
                        end
                        if r then
                            pureRhs[k] = (pureRhs[k] == nil or pureRhs[k]) and isCallFree(r)
                        end
                    end
                end
            end
        end
    end

    local candidates = {}
    for k, cnt in pairs(boolAssigns) do
        if cnt >= 2 then candidates[k] = true end
    end
    if next(candidates) == nil then return 0 end

    local disallowed = {}
    local function walkExpr(node, bad)
        if node == nil or type(node) ~= "table" or node.kind == nil then return end
        if isVarExp(node) then
            local k = key(node.scope, node.id)
            if candidates[k] and bad then disallowed[k] = true end
        end
        local childBad = bad
        if node.kind == AstKind.FunctionCallExpression
           or node.kind == AstKind.PassSelfFunctionCallExpression
           or node.kind == AstKind.TableConstructorExpression
           or node.kind == AstKind.FunctionLiteralExpression
           or node.kind == AstKind.AssignmentIndexing
           or node.kind == AstKind.LenExpression
           or node.kind == AstKind.NegateExpression then
            childBad = true
        elseif node.lhs and node.rhs then
            local arith = node.kind == AstKind.AddExpression
                or node.kind == AstKind.SubExpression
                or node.kind == AstKind.MulExpression
                or node.kind == AstKind.DivExpression
                or node.kind == AstKind.ModExpression
                or node.kind == AstKind.PowExpression
                or node.kind == AstKind.StrCatExpression
            if arith then childBad = true end
        end
        if node.kind == AstKind.FunctionLiteralExpression then return end
        if node.lhs then walkExpr(node.lhs, childBad); walkExpr(node.rhs, childBad)
        elseif node.rhs then walkExpr(node.rhs, childBad) end
        if node.base then walkExpr(node.base, childBad) end
        if node.index then walkExpr(node.index, childBad) end
        if node.args then
            for _, a in ipairs(node.args) do walkExpr(a, childBad) end
        end
        if node.entries then
            for _, e in ipairs(node.entries) do
                if e.key then walkExpr(e.key, childBad) end
                walkExpr(e.value, childBad)
            end
        end
    end

    local function walkStatement(st)
        if st.kind == AstKind.AssignmentStatement then
            for i, lhs in ipairs(st.lhs) do
                if lhs.kind == AstKind.AssignmentIndexing then
                    walkExpr(lhs, true)
                end
                walkExpr(st.rhs[i], false)
            end
        elseif st.kind == AstKind.FunctionCallStatement
            or st.kind == AstKind.PassSelfFunctionCallStatement then
            walkExpr(st.base, false)
            for _, a in ipairs(st.args) do walkExpr(a, false) end
        elseif st.kind == AstKind.ReturnStatement then
            for _, a in ipairs(st.args) do walkExpr(a, false) end
        elseif st.kind == AstKind.IfStatement then
            walkExpr(st.condition, false)
        elseif st.kind == AstKind.WhileStatement then
            walkExpr(st.condition, false)
        elseif st.kind == AstKind.RepeatStatement then
            walkExpr(st.condition, false)
        elseif st.kind == AstKind.ForStatement then
            walkExpr(st.initialValue, false)
            walkExpr(st.finalValue, false)
            walkExpr(st.incrementBy, false)
        elseif st.kind == AstKind.ForInStatement then
            for _, e in ipairs(st.expressions) do walkExpr(e, false) end
        elseif st.kind == AstKind.LocalVariableDeclaration then
            for _, e in ipairs(st.expressions) do walkExpr(e, false) end
        end
    end

    for _, leaf in ipairs(leaves) do
        for _, st in ipairs(leaf.block.statements) do
            walkStatement(st)
        end
    end

    local pinned, pinnedVars = 0, {}
    for k in pairs(candidates) do
        if not disallowed[k] and allReads[k] and #allReads[k] >= 1
           and pureRhs[k] ~= false then
            pinned = pinned + 1
            pinnedVars[k] = true
            for _, node in ipairs(allReads[k]) do
                node.__deobf_pin_true = true
            end
        end
    end

    if pinned > 0 then
        for _, leaf in ipairs(leaves) do
            visitast(Ast.TopNode(leaf.block), nil, function(node)
                if node.kind == AstKind.VariableExpression and node.__deobf_pin_true then
                    node.__deobf_pin_true = nil
                    return Ast.BooleanExpression(true)
                end
                return nil
            end)
            for _, st in ipairs(leaf.block.statements) do
                if st.kind == AstKind.AssignmentStatement then
                    for i, lhs in ipairs(st.lhs) do
                        if lhs.kind == AstKind.AssignmentVariable then
                            local k = key(lhs.scope, lhs.id)
                            if pinnedVars[k] and isCallFree(st.rhs[i]) then
                                st.rhs[i] = Ast.NilExpression()
                            end
                        end
                    end
                end
            end
        end
    end
    return pinned
end


-- Trap = SCC pada graf hidup (edge mati diabaikan) yang tidak punya exit
-- hidup ke luar SCC. Gerbang yang satu cabangnya masuk trap dipaksa ke
-- cabang aman lainnya.
local function rewireTamperGates(ctx, leaves, posVar, upvalsVar, allocVar, wrapperFn)
    local needReanalyze = false
    local leafById = {}
    for _, leaf in ipairs(leaves) do
        if leaf.ownId then leafById[leaf.ownId] = leaf end
    end
    return function(cfgOf)
        -- bangun graf hidup
        local liveSucc = {}
        for id, cfg in pairs(cfgOf) do
            local s = {}
            for _, e in ipairs(cfg.edges) do
                if not e.dead then table.insert(s, e.target) end
            end
            for _, ce in ipairs(cfg.condEdges) do
                if ce.condKnown == 1 then
                    table.insert(s, ce.target) -- false mati
                elseif ce.condKnown == 0 then
                    table.insert(s, ce.falseTarget) -- true mati
                else
                    table.insert(s, ce.target)
                    table.insert(s, ce.falseTarget)
                end
            end
            liveSucc[id] = s
        end

        -- SCC via Tarjan sederhana (iteratif tak perlu; jumlah blok kecil)
        local index, lowlink, onStack, stack = {}, {}, {}, {}
        local sccId, sccCount = {}, 0
        local counter = 0
        local ids = {}
        for id in pairs(liveSucc) do table.insert(ids, id) end

        local function strongconnect(v)
            index[v], lowlink[v] = counter, counter
            counter = counter + 1
            table.insert(stack, v)
            onStack[v] = true
            for _, w in ipairs(liveSucc[v] or {}) do
                if index[w] == nil then
                    strongconnect(w)
                    lowlink[v] = math.min(lowlink[v], lowlink[w])
                elseif onStack[w] then
                    lowlink[v] = math.min(lowlink[v], index[w])
                end
            end
            if lowlink[v] == index[v] then
                local comp = {}
                while true do
                    local w = table.remove(stack)
                    onStack[w] = nil
                    sccId[w] = sccCount
                    table.insert(comp, w)
                    if w == v then break end
                end
                sccCount = sccCount + 1
            end
        end
        for _, v in ipairs(ids) do
            if index[v] == nil then strongconnect(v) end
        end

        -- SCC trap: punya siklus (>= 1 edge internal) DAN tidak punya edge
        -- hidup keluar SCC
        local sccInternalEdge, sccHasExit = {}, {}
        for id, cfg in pairs(cfgOf) do
            local myScc = sccId[id]
            for _, e in ipairs(cfg.edges) do
                if not e.dead then
                    if sccId[e.target] == myScc then
                        sccInternalEdge[myScc] = true
                    else
                        sccHasExit[myScc] = true
                    end
                end
            end
            for _, ce in ipairs(cfg.condEdges) do
                local targets = {}
                if ce.condKnown == 1 then
                    table.insert(targets, ce.target)
                elseif ce.condKnown == 0 then
                    table.insert(targets, ce.falseTarget)
                else
                    table.insert(targets, ce.target)
                    table.insert(targets, ce.falseTarget)
                end
                for _, t in ipairs(targets) do
                    if sccId[t] == myScc then
                        sccInternalEdge[myScc] = true
                    else
                        sccHasExit[myScc] = true
                    end
                end
            end
        end
        local trapScc = {}
        for s = 0, sccCount - 1 do
            if sccInternalEdge[s] and not sccHasExit[s] then
                trapScc[s] = true
            end
        end
        local trapBlocks = {}
        for id, s in pairs(sccId) do
            if trapScc[s] then trapBlocks[id] = true end
        end

        -- poison: blok yang eksekusinya PASTI menyentuh trap.
        -- Propagasi universal ke belakang: blok beracun bila (a) termasuk
        -- trap SCC, (b) memanggil closure beracun, atau (c) SEMUA successor
        -- hidupnya beracun. (Eksistensial akan salah mempoison jalur yang
        -- masih punya cabang aman.)
        local closureVarStart = {}  -- regKey closure var -> startId
        for _, leaf in ipairs(leaves) do
            visitast(Ast.TopNode(leaf.block), nil, function(node)
                if node.kind == AstKind.FunctionCallExpression
                   and node.base.kind == AstKind.VariableExpression
                   and #node.args == 2 and isNum(node.args[1])
                   and node.args[2].kind == AstKind.TableConstructorExpression then
                    local nm = node.base.scope:getVariableName(node.base.id)
                    if nm and nm:match("^makeClosure") then
                        closureVarStart[
                            tostring(node.base.scope) .. ":" .. node.base.id
                        ] = node.args[1].value
                    end
                end
                return nil
            end)
        end

        local blockCallsClosure = {}
        for _, leaf in ipairs(leaves) do
            local calls = {}
            local bid = leaf.ownId
            visitast(Ast.TopNode(leaf.block), nil, function(node)
                if node.kind == AstKind.FunctionCallExpression
                   and node.base.kind == AstKind.VariableExpression then
                    calls[tostring(node.base.scope) .. ":" .. node.base.id] = true
                end
                return nil
            end)
            if bid then blockCallsClosure[bid] = calls end
        end

        local poison = {}
        for id in pairs(trapBlocks) do poison[id] = true end

        -- successor hidup per blok
        local liveSuccOf = {}
        for id, cfg in pairs(cfgOf) do
            local s = {}
            for _, e in ipairs(cfg.edges) do
                if not e.dead then table.insert(s, e.target) end
            end
            for _, ce in ipairs(cfg.condEdges) do
                if ce.condKnown == 1 then
                    table.insert(s, ce.target)
                elseif ce.condKnown == 0 then
                    table.insert(s, ce.falseTarget)
                else
                    table.insert(s, ce.target)
                    table.insert(s, ce.falseTarget)
                end
            end
            liveSuccOf[id] = s
        end

        -- fixpoint universal
        for _ = 1, 6 do
            local added = false
            -- (b) blok yang memanggil closure beracun
            for bid, calls in pairs(blockCallsClosure) do
                if not poison[bid] then
                    for rk in pairs(calls) do
                        local startId = closureVarStart[rk]
                        if startId and poison[startId] then
                            poison[bid] = true
                            added = true
                        end
                    end
                end
            end
            -- (c) semua successor hidup beracun
            for bid, succs in pairs(liveSuccOf) do
                if not poison[bid] and #succs > 0 then
                    local all = true
                    for _, t in ipairs(succs) do
                        if not poison[t] then all = false break end
                    end
                    if all then
                        poison[bid] = true
                        added = true
                    end
                end
            end
            if not added then break end
        end

        -- reachable helper: BFS yang BERHENTI di blok berisi gate-dispatch
        -- (gate = checkpoint yang akan dipaksa ke cabang aman masing-masing)
        local gateBlocks = {}
        for _, leaf in ipairs(leaves) do
            for _, st in ipairs(leaf.block.statements) do
                if st.kind == AstKind.AssignmentStatement then
                    for i, lhs in ipairs(st.lhs) do
                        if lhs.kind == AstKind.AssignmentVariable
                           and lhs.scope == posVar.scope and lhs.id == posVar.id then
                            local r = st.rhs[i]
                            if r and r.kind == AstKind.OrExpression
                               and r.lhs.kind == AstKind.AndExpression
                               and isNum(r.rhs) and isNum(r.lhs.rhs) then
                                gateBlocks[leaf.ownId] = true
                            end
                        end
                    end
                end
            end
        end
        local reachCache = {}
        local function reachableFrom(bid)
            if reachCache[bid] then return reachCache[bid] end
            local set = {}
            local queue = { bid }
            while #queue > 0 do
                local b = table.remove(queue)
                if not set[b] and cfgOf[b] then
                    set[b] = true
                    if not gateBlocks[b] then
                        local cfg = cfgOf[b]
                        for _, e in ipairs(cfg.edges) do
                            if not e.dead then table.insert(queue, e.target) end
                        end
                        for _, ce in ipairs(cfg.condEdges) do
                            table.insert(queue, ce.target)
                            table.insert(queue, ce.falseTarget)
                        end
                    end
                end
            end
            reachCache[bid] = set
            return set
        end

        local function isPosTarget(lhs)
            return lhs ~= nil and lhs.kind == AstKind.AssignmentVariable
                and lhs.scope == posVar.scope and lhs.id == posVar.id
        end

        -- netralkan slot upvalue "valid" Anti-Tamper:
        -- 1) tiap pemanggilan allocUpval (b()) diberi nomor urut => id slot.
        -- 2) slot valid = slot yang pernah ditulis dengan konstanta STRING
        --    (marker `valid = '<random>'`).
        -- 3) semua penulisan `UPVALS[R] = X` di wilayah yang R-nya diketahui
        --    memegang slot valid dipaksa `true` (cek line-number Anti-Tamper
        --    gagal pada output multi-baris; valid=true = aman).
        local function isAllocCall(expr)
            return expr ~= nil and expr.kind == AstKind.FunctionCallExpression
                and isVarExp(expr.base)
                and expr.base.scope == allocVar.scope
                and expr.base.id == allocVar.id
                and #expr.args == 0
        end

        -- nomor urut alloc per lokasi (st, i) — sama untuk semua blok karena
        -- urutan eksekusi statis mengikuti urutan pembuatan blok; kita pakai
        -- identitas node ekspresi call sebagai kunci urutan global.
        local allocSeq = {}
        local seqCounter = 0
        do
            -- urutan alloc = urutan kemunculan call di AST (konservatif)
            visitast(wrapperFn, nil, function(node)
                if isAllocCall(node) then
                    seqCounter = seqCounter + 1
                    allocSeq[node] = seqCounter
                end
                return nil
            end)
        end

        -- identifikasi slot valid: tulisan UPVALS[R] = <konstanta string>
        local validSeq
        for _, leaf in ipairs(leaves) do
            local knownAlloc, knownStr = {}, {}
            local function regKey(n)
                return tostring(n.scope) .. ":" .. n.id
            end
            for _, st in ipairs(leaf.block.statements) do
                if st.kind == AstKind.AssignmentStatement then
                    for i, lhs in ipairs(st.lhs) do
                        if lhs.kind == AstKind.AssignmentVariable then
                            local r = st.rhs[i]
                            local k = regKey(lhs)
                            if isAllocCall(r) then
                                knownAlloc[k] = allocSeq[r]
                                knownStr[k] = nil
                            elseif r and r.kind == AstKind.StringExpression then
                                knownAlloc[k] = nil
                                knownStr[k] = true
                            elseif r and r.kind == AstKind.FunctionCallExpression
                               and isVarExp(r.base) then
                                -- panggilan non-closure (mis. getter ConstantArray)
                                -- dianggap kemungkinan marker string
                                local nm = r.base.scope:getVariableName(r.base.id)
                                if not (nm and nm:match("^makeClosure")) then
                                    knownAlloc[k] = nil
                                    knownStr[k] = true
                                else
                                    knownAlloc[k] = nil
                                    knownStr[k] = nil
                                end
                            elseif r and isVarExp(r) then
                                local srcKey = regKey(r)
                                knownAlloc[k] = knownAlloc[srcKey]
                                knownStr[k] = knownStr[srcKey]
                            else
                                knownAlloc[k] = nil
                                knownStr[k] = nil
                            end
                        end
                    end
                    for i, lhs in ipairs(st.lhs) do
                        if lhs.kind == AstKind.AssignmentIndexing
                           and isVarExp(lhs.base)
                           and lhs.base.scope == upvalsVar.scope
                           and lhs.base.id == upvalsVar.id
                           and isVarExp(lhs.index) then
                            if DEBUGVM and leaf.ownId == 10116436 then
                                local rhsName = "?"
                                pcall(function()
                                    rhsName = st.rhs[i].scope:getVariableName(st.rhs[i].id)
                                end)
                                local idxName = "?"
                                pcall(function()
                                    idxName = lhs.index.scope:getVariableName(lhs.index.id)
                                end)
                                print("DBG-markercheck:", "idx-reg=", idxName,
                                    "knownAlloc=", tostring(knownAlloc[regKey(lhs.index)]),
                                    "rhs-reg=", rhsName,
                                    "knownStr(rhs)=", tostring(st.rhs[i] and isVarExp(st.rhs[i])
                                        and knownStr[regKey(st.rhs[i])]))
                            end
                            if knownAlloc[regKey(lhs.index)]
                               and st.rhs[i] and isVarExp(st.rhs[i])
                               and knownStr[regKey(st.rhs[i])] then
                                validSeq = knownAlloc[regKey(lhs.index)]
                            end
                        end
                    end
                end
            end
        end

        local nvalid = 0
        if validSeq and ctx.opts.aggressiveAT then
          if true then
            for _, leaf in ipairs(leaves) do
                local knownAlloc = {}
                local slotReadRegs = {}
                for _, st in ipairs(leaf.block.statements) do
                    if st.kind == AstKind.AssignmentStatement then
                        for i, lhs in ipairs(st.lhs) do
                            if lhs.kind == AstKind.AssignmentVariable then
                                local r = st.rhs[i]
                                if isAllocCall(r) then
                                    knownAlloc[tostring(lhs.scope) .. ":" .. lhs.id] =
                                        allocSeq[r]
                                elseif r and isVarExp(r) then
                                    local srcKey = tostring(r.scope) .. ":" .. r.id
                                    knownAlloc[tostring(lhs.scope) .. ":" .. lhs.id] =
                                        knownAlloc[srcKey]
                                else
                                    knownAlloc[tostring(lhs.scope) .. ":" .. lhs.id] = nil
                                end
                            end
                        end
                        for i, lhs in ipairs(st.lhs) do
                            if lhs.kind == AstKind.AssignmentIndexing
                               and isVarExp(lhs.base)
                               and lhs.base.scope == upvalsVar.scope
                               and lhs.base.id == upvalsVar.id
                               and isVarExp(lhs.index)
                               and knownAlloc[tostring(lhs.index.scope) .. ":" .. lhs.index.id]
                                   == validSeq then
                                -- penulisan slot valid -> paksa true
                                st.rhs[i] = Ast.BooleanExpression(true)
                                nvalid = nvalid + 1
                            elseif lhs.kind == AstKind.AssignmentVariable
                               and st.rhs[i]
                               and st.rhs[i].kind == AstKind.IndexExpression
                               and isVarExp(st.rhs[i].base)
                               and st.rhs[i].base.scope == upvalsVar.scope
                               and st.rhs[i].base.id == upvalsVar.id
                               and isVarExp(st.rhs[i].index)
                               and knownAlloc[tostring(st.rhs[i].index.scope) ..
                                   ":" .. st.rhs[i].index.id] == validSeq then
                                -- pembacaan slot valid -> reg = pembacaan valid
                                slotReadRegs[
                                    tostring(lhs.scope) .. ":" .. lhs.id] = true
                            end
                        end
                    end
                end
                -- == yang melibatkan pembacaan slot valid -> true
                if next(slotReadRegs) ~= nil then
                    visitast(Ast.TopNode(leaf.block), nil, function(node)
                        if node.kind == AstKind.EqualsExpression then
                            local l, r = node.lhs, node.rhs
                            local lk = isVarExp(l) and tostring(l.scope) .. ":" .. l.id
                            local rk = isVarExp(r) and tostring(r.scope) .. ":" .. r.id
                            if (lk and slotReadRegs[lk]) or (rk and slotReadRegs[rk]) then
                                return Ast.BooleanExpression(true)
                            end
                        end
                        return nil
                    end)
                end
            end
            ctx.report.antitamper_removed = true
            needReanalyze = true
            end
        end
        ctx.log(string.format("VM: slot valid = %s, tulisan dipaksa true: %d",
            tostring(validSeq), nvalid))

        -- aturan wait-loop: dispatch yang kondisinya dibaca LANGSUNG dari
        -- UPVALS di blok yang sama, dan SALAH SATU cabangnya masuk SCC
        -- sendiri sementara blok tujuan cabang itu KOSONG (hanya lompatan)
        -- = ciri `repeat until valid` milik Anti-Tamper -> paksa cabang lain.
        local function upvalsReadInBlock(leaf, cond)
            if not isVarExp(cond) then return false end
            local ck = tostring(cond.scope) .. ":" .. cond.id
            for _, st in ipairs(leaf.block.statements) do
                if st.kind == AstKind.AssignmentStatement then
                    for i, lhs in ipairs(st.lhs) do
                        if lhs.kind == AstKind.AssignmentVariable
                           and tostring(lhs.scope) .. ":" .. lhs.id == ck then
                            local r = st.rhs[i]
                            if r and r.kind == AstKind.IndexExpression
                               and isVarExp(r.base)
                               and r.base.scope == upvalsVar.scope
                               and r.base.id == upvalsVar.id then
                                return true
                            end
                            return false -- di-assign dari sumber lain
                        end
                    end
                end
            end
            return false
        end
        local function isEmptyJumpBlock(bid)
            local leaf = leafById[bid]
            if not leaf then return false end
            for _, st in ipairs(leaf.block.statements) do
                if st.kind ~= AstKind.AssignmentStatement then
                    return false
                end
                for i, lhs in ipairs(st.lhs) do
                    if lhs.kind ~= AstKind.AssignmentVariable then
                        return false
                    end
                    local r = st.rhs[i]
                    if r ~= nil and r.kind ~= AstKind.NumberExpression
                       and r.kind ~= AstKind.BooleanExpression
                       and r.kind ~= AstKind.NilExpression
                       and r.kind ~= AstKind.VariableExpression then
                        return false
                    end
                end
            end
            return true
        end

        return rewired, trapBlocks, needReanalyze
    end
end

-- ================================================================== APPLY ==
function M.apply(ctx, ast)
    local w = findWrapper(ctx, ast)
    if not w then return nil end

    local roles = mapRoles(w)
    if not roles then
        ctx.warn("VM: role machinery gagal dipetakan")
        return nil
    end

    local fn = w.fn
    local wrapperScope = fn.body.scope
    local params = fn.args

    -- 7 param bootstrap: cocokkan BERDASARKAN BENTUK ekspresi argumen
    -- (urutan params & args di-shuffle terpisah oleh obfuscator)
    local function classifyBootstrap(arg)
        if arg == nil then return nil end
        if arg.kind == AstKind.TableConstructorExpression then
            return "arg"
        end
        if arg.kind == AstKind.VariableExpression and arg.scope and arg.scope.isGlobal then
            local nm = arg.scope:getVariableName(arg.id)
            if nm == "newproxy" then return "newproxy" end
            if nm == "setmetatable" then return "setmt" end
            if nm == "getmetatable" then return "getmt" end
            if nm == "select" then return "select" end
        end
        if arg.kind == AstKind.OrExpression then
            -- env: getfenv and getfenv() or _ENV
            local function hasGetfenv(n)
                if n == nil or type(n) ~= "table" then return false end
                if isVarExp(n) and n.scope and n.scope.isGlobal
                   and n.scope:getVariableName(n.id) == "getfenv" then return true end
                local r = false
                pcall(function()
                    if n.lhs then r = hasGetfenv(n.lhs) or hasGetfenv(n.rhs)
                    elseif n.rhs then r = hasGetfenv(n.rhs) end
                    if n.base then r = r or hasGetfenv(n.base) end
                end)
                return r
            end
            if hasGetfenv(arg) then return "env" end
            return "unpack" -- unpack or table["unpack"]
        end
        return nil
    end

    local roleOfParam = {}
    local assigned = {}
    for i = 1, 7 do
        if params[i] and params[i].kind == AstKind.VariableExpression then
            local role = classifyBootstrap(w.bootstrapArgs and w.bootstrapArgs[i])
            if role then
                roleOfParam[role] = i
                assigned[i] = true
                setVarName(params[i].scope, params[i].id, role)
            end
        end
    end
    -- fallback: role yang belum terpetakan diisi param yang belum ditugaskan
    local allRoles = { "env", "unpack", "newproxy", "setmt", "getmt", "select", "arg" }
    for _, role in ipairs(allRoles) do
        if not roleOfParam[role] then
            for i = 1, 7 do
                if not assigned[i] and params[i] and params[i].kind == AstKind.VariableExpression then
                    roleOfParam[role] = i
                    assigned[i] = true
                    setVarName(params[i].scope, params[i].id, role)
                    break
                end
            end
        end
    end

    -- machinery
    local roleVars = {}
    local emptyTables = {}
    for _, r in ipairs(roles) do
        local role = r.role
        if role == "container" then
            roleVars.container = r
        elseif role == "emptyTable" then
            table.insert(emptyTables, r)
        elseif role == "curUpvalId" then
            roleVars.curUpvalId = r
            setVarName(r.var.scope, r.var.id, "CURRENT_UPVAL_ID")
        elseif role == "allocUpval" then
            roleVars.allocUpval = r
            setVarName(r.var.scope, r.var.id, "allocUpval")
        elseif role == "proxyFunc" then
            roleVars.proxyFunc = r
            setVarName(r.var.scope, r.var.id, "makeUpvalProxy")
        elseif role == "gcFunc" then
            roleVars.gcFunc = r
            setVarName(r.var.scope, r.var.id, "upvalGc")
        elseif role == "freeUpval" then
            roleVars.freeUpval = r
            setVarName(r.var.scope, r.var.id, "freeUpval")
        elseif role == "unknownFn" then
            setVarName(r.var.scope, r.var.id, "vmHelper")
        elseif role:match("^closure%d+$") then
            local arity = role:match("^closure(%d+)$")
            setVarName(r.var.scope, r.var.id, "makeClosure" .. arity)
        end
    end
    if not roleVars.container then
        ctx.warn("VM: container function tidak ditemukan")
        return nil
    end

    local containerRhs = roleVars.container.rhs
    local contScope = containerRhs.body.scope
    setVarName(w.entryVar.scope, w.entryVar.id, "makeClosureVararg")

    -- dua tabel kosong -> UPVALS / UPVAL_REFS (yang paling sering dirujuk
    -- di container = UPVALS)
    local upvalsVar, refCountsVar
    do
        local refs = {}
        visitast(Ast.TopNode(containerRhs.body), function(node)
            if isVarExp(node) then
                for idx, r in ipairs(emptyTables) do
                    if node.scope == r.var.scope and node.id == r.var.id then
                        refs[idx] = (refs[idx] or 0) + 1
                    end
                end
            end
            return nil
        end, nil)
        local best, bestN
        for idx, n in pairs(refs) do
            if not bestN or n > bestN then best, bestN = idx, n end
        end
        best = best or 1
        upvalsVar = emptyTables[best]
        for idx, r in ipairs(emptyTables) do
            if idx ~= best then refCountsVar = r end
        end
        setVarName(upvalsVar.var.scope, upvalsVar.var.id, "UPVALS")
        if refCountsVar then
            setVarName(refCountsVar.var.scope, refCountsVar.var.id, "UPVAL_REFS")
        end
    end

    -- container params
    local posP, argsP, upvP, gcP = containerRhs.args[1], containerRhs.args[2],
        containerRhs.args[3], containerRhs.args[4]
    local posVar = { scope = posP.scope, id = posP.id }
    local argsVar = { scope = argsP.scope, id = argsP.id }
    local proxyVar = { scope = gcP.scope, id = gcP.id }
    setVarName(posVar.scope, posVar.id, "pos")
    setVarName(argsVar.scope, argsVar.id, "args")
    setVarName(upvP.scope, upvP.id, "upvals")
    setVarName(proxyVar.scope, proxyVar.id, "proxy")

    -- RET & registers
    local contBody = containerRhs.body
    local retVar, bigTableVar
    local registerVarList = {}
    for _, st in ipairs(contBody.statements) do
        if st.kind == AstKind.LocalVariableDeclaration and st.scope == contScope then
            for i, id in ipairs(st.ids) do
                local e = st.expressions[i]
                if e == nil then
                    table.insert(registerVarList, id)
                elseif e.kind == AstKind.TableConstructorExpression and #e.entries == 0 then
                    bigTableVar = id
                end
            end
        end
    end
    do
        -- RET = variabel yang dibaca oleh `return unpack(<RET>)` di akhir container
        local lastStat = contBody.statements[#contBody.statements]
        if lastStat and lastStat.kind == AstKind.ReturnStatement
           and #lastStat.args == 1
           and lastStat.args[1].kind == AstKind.FunctionCallExpression
           and #lastStat.args[1].args == 1
           and isVarExp(lastStat.args[1].args[1]) then
            retVar = lastStat.args[1].args[1].id
        end
    end
    if not retVar then
        ctx.warn("VM: register RET tidak ditemukan")
        return nil
    end
    setVarName(contScope, retVar, "RET")
    local rn = 0
    for _, id in ipairs(registerVarList) do
        if id ~= retVar and id ~= bigTableVar then
            rn = rn + 1
            setVarName(contScope, id, "R" .. rn)
        end
    end
    if bigTableVar then
        setVarName(contScope, bigTableVar, "BT")
    end

    -- ekstraksi blok
    local ext = collectLeaves(contBody, posVar)
    if not ext then
        ctx.warn("VM: dispatch tree tidak dapat diekstrak")
        return nil
    end
    local leaves = ext.leaves

    local envVar
    if roleOfParam["env"] then
        envVar = { scope = wrapperScope, id = params[roleOfParam["env"]].id }
    end
    local retVarFull = { scope = contScope, id = retVar }

    for _, leaf in ipairs(leaves) do
        leaf.cfg = analyzeLeaf(leaf, posVar, retVarFull, envVar)
    end

    -- stub debug
    local nstub = 0
    if ctx.opts.stripAntiTamper then
        nstub = stubDebugGlobals(leaves, envVar)
    end

    -- id yang dirujuk
    local referencedIds = {}
    local function refId(id, src)
        if type(id) == "number" then
            referencedIds[id] = true
            if DEBUGVM then print("DBG-refid:", id, src or "?") end
        end
    end
    local closureStarts = {}
    for li, leaf in ipairs(leaves) do
        for _, e in ipairs(leaf.cfg.edges) do
            if not e.dead then refId(e.target, "edge leaf" .. li) end
        end
        for _, ce in ipairs(leaf.cfg.condEdges) do refId(ce.target, "cond leaf" .. li) end
        visitast(Ast.TopNode(leaf.block), nil, function(node)
            if node.kind == AstKind.FunctionCallExpression
               and node.base.kind == AstKind.VariableExpression
               and #node.args == 2 and isNum(node.args[1])
               and node.args[2].kind == AstKind.TableConstructorExpression then
                local name = node.base.scope:getVariableName(node.base.id)
                if name and name:match("^makeClosure") then
                    refId(node.args[1].value)
                    table.insert(closureStarts, node.args[1].value)
                end
            end
            return nil
        end)
    end
    refId(w.startId)
    if DEBUGVM then
        local ids = {}
        for id in pairs(referencedIds) do table.insert(ids, id) end
        table.sort(ids)
        print("DBG-ids:", table.concat(ids, ", "))
        print("DBG-startId:", w.startId)
    end

    -- map id -> leaf via rentang
    local idForLeaf, leafForId = {}, {}
    for id in pairs(referencedIds) do
        for li, leaf in ipairs(leaves) do
            if id > leaf.lo and id < leaf.hi then
                leafForId[li] = id
                idForLeaf[id] = li
                break
            end
        end
    end

    -- pin register valid (heuristik boolean-literal)
    local npin = 0
    if ctx.opts.stripAntiTamper and not ctx.opts.aggressiveAT then
        npin = pinValidityRegisters(leaves)
        if npin > 0 then
            ctx.report.antitamper_removed = true
            for _, leaf in ipairs(leaves) do
                leaf.cfg = analyzeLeaf(leaf, posVar, retVarFull, envVar)
            end
        end
    end

    -- netralkan gerbang Anti-Tamper (butuh ownId + cfg per id)
    local nrewire = 0
    if ctx.opts.stripAntiTamper then
        local cfgOf = {}
        for li, leaf in ipairs(leaves) do
            local id = leafForId[li]
            if id then
                leaf.ownId = id
            end
        end
        -- analisis ulang dengan ownId diketahui (untuk back-edge pos = R_x)
        for _, leaf in ipairs(leaves) do
            leaf.cfg = analyzeLeaf(leaf, posVar, retVarFull, envVar)
        end
        for li, leaf in ipairs(leaves) do
            local id = leafForId[li]
            if id then
                cfgOf[id] = leaf.cfg
            end
        end
        local rewire = rewireTamperGates(ctx, leaves, posVar, upvalsVar.var, roleVars.allocUpval.var, w.fn)
        local okR, errR, needRA = pcall(rewire, cfgOf)
        if not okR then
            ctx.warn("VM: gate-rewiring gagal: " .. tostring(errR))
            nrewire = 0
        else
            nrewire = errR or 0
            if errR and needRA then
                for _, leaf in ipairs(leaves) do
                    leaf.cfg = analyzeLeaf(leaf, posVar, retVarFull, envVar)
                end
            end
        end
        if nrewire > 0 then
            ctx.report.antitamper_removed = true
            for _, leaf in ipairs(leaves) do
                leaf.cfg = analyzeLeaf(leaf, posVar, retVarFull, envVar)
            end
        end
    end

    if DEBUGVM then
        for li, leaf in ipairs(leaves) do
            print("DBG-map leaf", li, "-> id", tostring(leafForId[li]),
                "edges=", #leaf.cfg.edges, "cond=", #leaf.cfg.condEdges,
                "halt=", tostring(leaf.cfg.halt))
        end
        local st0 = leaves[1] and leaves[1].block.statements or {}
        print("DBG-leaf1 first stmts:")
        for i = 1, math.min(6, #st0) do
            print("   ", i, st0[i].kind)
        end
    end

    -- reachability
    local reach = {}
    local function dfs(id)
        if reach[id] then return end
        reach[id] = true
        local li = idForLeaf[id]
        if not li then return end
        local cfg = leaves[li].cfg
        for _, e in ipairs(cfg.edges) do
            if not e.dead then dfs(e.target) end
        end
        for _, ce in ipairs(cfg.condEdges) do dfs(ce.target) end
    end
    dfs(w.startId)
    for _, cs in ipairs(closureStarts) do
        dfs(cs)
    end

    local pruned, keptLeaves = 0, {}
    for li, leaf in ipairs(leaves) do
        local id = leafForId[li]
        if id and reach[id] then
            leaf.ownId = id
            table.insert(keptLeaves, leaf)
        else
            pruned = pruned + 1
        end
    end

    -- urutan blok per fungsi (DFS mengikuti penerus)
    local succ = {}
    for _, leaf in ipairs(keptLeaves) do succ[leaf.ownId] = leaf end
    local function orderFrom(startId)
        local order, visited = {}, {}
        local function visit(id)
            if visited[id] then return end
            visited[id] = true
            local leaf = succ[id]
            if not leaf then return end
            table.insert(order, leaf)
            local cfg = leaf.cfg
            local liveFirst
            for _, e in ipairs(cfg.edges) do
                if not e.dead and not liveFirst then liveFirst = e.target end
            end
            if liveFirst then visit(liveFirst) end
            for _, ce in ipairs(cfg.condEdges) do visit(ce.target) end
            for _, e in ipairs(cfg.edges) do
                if not e.dead and e.target ~= liveFirst then visit(e.target) end
            end
        end
        visit(startId)
        return order
    end

    local orderedBlocks, covered = {}, {}
    local function addOrder(startId)
        for _, leaf in ipairs(orderFrom(startId)) do
            if not covered[leaf] then
                covered[leaf] = true
                table.insert(orderedBlocks, leaf)
            end
        end
    end
    addOrder(w.startId)
    local seenStarts = { [w.startId] = true }
    for _, cs in ipairs(closureStarts) do
        if not seenStarts[cs] then
            seenStarts[cs] = true
            addOrder(cs)
        end
    end
    for _, leaf in ipairs(keptLeaves) do
        if not covered[leaf] then
            covered[leaf] = true
            table.insert(orderedBlocks, leaf)
        end
    end

    -- ------------------------------------------------------- susun AST ----
    local vmScope = newScope(contScope)
    local dispatchBlock = Ast.Block({}, vmScope)
    local firstCond, firstBlock
    local elseifs = {}
    for bi, leaf in ipairs(orderedBlocks) do
        local cond = Ast.EqualsExpression(
            Ast.VariableExpression(posVar.scope, posVar.id),
            Ast.NumberExpression(leaf.ownId))
        if bi == 1 then
            firstCond, firstBlock = cond, leaf.block
        else
            table.insert(elseifs, { condition = cond, body = leaf.block })
        end
    end
    if firstCond then
        table.insert(dispatchBlock.statements,
            Ast.IfStatement(firstCond, firstBlock, elseifs, nil))
    end

    local newBodyStats = {}
    for _, st in ipairs(contBody.statements) do
        if st.kind == AstKind.LocalVariableDeclaration and st.scope == contScope then
            table.insert(newBodyStats, st)
        end
    end
    if firstCond then
        table.insert(newBodyStats, Ast.WhileStatement(
            dispatchBlock, Ast.VariableExpression(posVar.scope, posVar.id)))
    end
    table.insert(newBodyStats, Ast.AssignmentStatement(
        { Ast.AssignmentVariable(posVar.scope, posVar.id) },
        { Ast.LenExpression(Ast.VariableExpression(proxyVar.scope, proxyVar.id)) }))
    table.insert(newBodyStats, Ast.ReturnStatement({
        Ast.FunctionCallExpression(
            Ast.VariableExpression(wrapperScope, params[roleOfParam["unpack"]].id),
            { Ast.VariableExpression(contScope, retVar) })
    }))
    containerRhs.body = Ast.Block(newBodyStats, contScope)

    -- program flatten
    local outStats = {}

    -- 7 bootstrap
    for i = 1, 7 do
        local valExpr = (w.bootstrapArgs and w.bootstrapArgs[i]) or Ast.NilExpression()
        table.insert(outStats, Ast.LocalVariableDeclaration(
            wrapperScope, { params[i].id }, { valExpr }))
    end

    -- forward declarations machinery
    local machinery = {}
    local function addM(role)
        for _, r in ipairs(roles) do
            if r.role == role then table.insert(machinery, r) end
        end
    end
    addM("emptyTable"); addM("curUpvalId"); addM("allocUpval")
    addM("gcFunc"); addM("freeUpval"); addM("proxyFunc")
    for _, r in ipairs(roles) do
        if r.role:match("^closure%d+$") or r.role == "unknownFn" then
            table.insert(machinery, r)
        end
    end
    table.insert(machinery, roleVars.container)

    local fwdIds = {}
    for _, r in ipairs(machinery) do
        table.insert(fwdIds, r.var.id)
    end
    table.insert(outStats, Ast.LocalVariableDeclaration(wrapperScope, fwdIds, {}))
    for _, r in ipairs(machinery) do
        table.insert(outStats, Ast.AssignmentStatement(
            { Ast.AssignmentVariable(r.var.scope, r.var.id) }, { r.rhs }))
    end

    -- return akhir
    table.insert(outStats, Ast.ReturnStatement({ w.outerCall }))

    ctx.report.vm_functions = 0
    for _ in pairs(seenStarts) do ctx.report.vm_functions = ctx.report.vm_functions + 1 end
    ctx.report.vm_blocks = #keptLeaves
    if pruned > 0 then
        ctx.log("VM: " .. pruned .. " blok tidak terjangkau dibuang (dead code)")
    end
    ctx.log(string.format("VM: %d blok dipulihkan, %d fungsi, stub debug=%d, pin valid=%d",
        #keptLeaves, ctx.report.vm_functions, nstub, nrewire))

    ctx.markStep("Vmify-devirtualisasi")
    ctx.vmOutput = true

    -- bangun AST baru lalu kembalikan sebagai teks
    if w.location.type == "rootReturn" then
        -- pertahankan statement root lain (mis. injeksi ConstantArray)
        local restStats = {}
        for _, st in ipairs(ast.body.statements) do
            if st ~= w.location.stmt then table.insert(restStats, st) end
        end
        for _, st in ipairs(outStats) do
            table.insert(restStats, st)
        end
        local newRoot = Ast.Block(restStats, ast.body.scope)
        local top = Ast.TopNode(newRoot)
        return ctx.unparse(top, false)
    else
        -- nested: ganti statement return yang membungkus wrapper
        local host = w.location.stmt
        if host then
            -- temukan block yang memuat host
            local replaced = false
            visitast(ast, function(node)
                if node.kind == AstKind.Block and not replaced then
                    for i, st in ipairs(node.statements) do
                        if st == host then
                            local out = {}
                            for j = 1, i - 1 do
                                table.insert(out, node.statements[j])
                            end
                            for _, s in ipairs(outStats) do
                                table.insert(out, s)
                            end
                            for j = i + 1, #node.statements do
                                table.insert(out, node.statements[j])
                            end
                            node.statements = out
                            replaced = true
                            break
                        end
                    end
                end
                return nil
            end, nil)
            if replaced then
                return ctx.unparse(ast, false)
            end
        end
        ctx.warn("VM: lokasi wrapper nested tidak ditemukan untuk diganti")
        return nil
    end
end

return M
]==]
FILES["web_api"] = [==[-- ============================================================================
--  web_api.lua  --  inti deobfuscator versi string-in/string-out.
--  Dipakai oleh harness Node (Fengari/wasmoon) maupun langsung di browser.
--  Tidak memakai io/os/debug.getinfo agar jalan di sandbox browser.
--
--  DEOBF.run(code, opts)  ->  string JSON:
--    { ok, readable, runnable, report:{steps[],strings,constants,vmf,vmb,at,
--      warnings[],layers}, err }
-- ============================================================================

local Ast       = require("prometheus.ast")
local Enums     = require("prometheus.enums")
local Parser    = require("prometheus.parser")
local Unparser  = require("prometheus.unparser")
local visitast  = require("prometheus.visitast")
local AstKind   = Ast.AstKind

-- bisangkan logger internal Prometheus (error ditangani via pcall/JSON)
do
    local okLogger, logger = pcall(require, "logger")
    if okLogger and logger then
        logger.logCallback = function() end
        logger.debugCallback = function() end
        logger.warnCallback = function() end
        -- error: tetap lempar error (ditangkap pcall), tapi tanpa print
        logger.errorCallback = function(...) error(...) end
        if logger.LogLevel then logger.logLevel = logger.LogLevel.Error end
    end
end

local passes = {}
local function loadPass(name)
    if passes[name] then return passes[name] end
    local ok, mod = pcall(require, "passes." .. name)
    if not ok then error("gagal memuat pass '" .. name .. "': " .. tostring(mod), 0) end
    passes[name] = mod
    return mod
end

-- --------------------------------------------------------------- util JSON --
local function jsonEscape(s)
    s = tostring(s)
    s = s:gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('\n', '\\n')
         :gsub('\r', '\\r'):gsub('\t', '\\t')
    s = s:gsub('[%c]', function(c) return string.format('\\u%04x', string.byte(c)) end)
    return s
end

local function jsonEncode(t)
    local parts = {}
    for k, v in pairs(t) do
        local key = '"' .. jsonEscape(k) .. '":'
        if type(v) == "string" then
            parts[#parts+1] = key .. '"' .. jsonEscape(v) .. '"'
        elseif type(v) == "number" then
            parts[#parts+1] = key .. tostring(v)
        elseif type(v) == "boolean" then
            parts[#parts+1] = key .. tostring(v)
        elseif type(v) == "table" then
            local inner = {}
            for i, x in ipairs(v) do
                inner[#inner+1] = '"' .. jsonEscape(x) .. '"'
            end
            parts[#parts+1] = key .. '[' .. table.concat(inner, ',') .. ']'
        end
    end
    return '{' .. table.concat(parts, ',') .. '}'
end

-- -------------------------------------------------------------- konteks ----
local function buildCtx(report, log)
    local ctx
    ctx = {
        Ast = Ast,
        AstKind = AstKind,
        visitast = visitast,
        Enums = Enums,

        report = report,
        log = log,
        warn = function(msg)
            table.insert(report.warnings, msg)
            log("PERINGATAN: " .. msg)
        end,
        markStep = function(name)
            for _, s in ipairs(report.steps) do
                if s == name then return end
            end
            table.insert(report.steps, name)
        end,

        opts = {
            keepVM = false,
            stripAntiTamper = true,
            aggressiveAT = false,
            rename = true,
            pretty = true,
        },

        isNumber = function(n) return n.kind == AstKind.NumberExpression end,
        isString = function(n) return n.kind == AstKind.StringExpression end,
        isBool   = function(n) return n.kind == AstKind.BooleanExpression end,
        isNil    = function(n) return n.kind == AstKind.NilExpression end,

        constValue = function(n)
            if n.kind == AstKind.NumberExpression or n.kind == AstKind.StringExpression
               or n.kind == AstKind.BooleanExpression then
                return n.value
            end
            return nil
        end,

        isVar = function(n, scope, id)
            if not n then return false end
            if n.kind ~= AstKind.VariableExpression and n.kind ~= AstKind.AssignmentVariable then
                return false
            end
            return n.scope == scope and n.id == id
        end,

        parse = function(code)
            local p = Parser:new({ LuaVersion = Enums.LuaVersion.Lua51 })
            p.disableLog = true  -- jangan print error; ditangani pcall
            return p:parse(code)
        end,
        unparse = function(ast, pretty)
            return Unparser:new({
                LuaVersion = Enums.LuaVersion.Lua51,
                PrettyPrint = pretty and true or false,
            }):unparse(ast)
        end,
        unparseExpr = function(expr, pretty)
            local top = Ast.TopNode(Ast.Block({
                Ast.ReturnStatement({ expr })
            }, expr.scope or Ast.Scope and nil))
            return Unparser:new({
                LuaVersion = Enums.LuaVersion.Lua51,
                PrettyPrint = false,
            }):unparse(top)
        end,
    }

    -- sandbox: env stdlib aman tanpa io/os/load/require/dofile
    local safeEnv = {
        string = string, math = math, table = table,
        ipairs = ipairs, pairs = pairs, next = next,
        type = type, tonumber = tonumber, tostring = tostring,
        unpack = unpack or table.unpack, select = select,
        setmetatable = setmetatable, getmetatable = getmetatable,
        rawget = rawget, rawset = rawset, rawequal = rawequal,
        pcall = pcall, xpcall = xpcall,
        print = function() end,
    }
    -- shim kecil utk kode hasil obfuscator yang menyentuh fitur 5.1
    safeEnv.newproxy = function(u)
        if u then return setmetatable({}, {}) end
        return setmetatable({}, {})
    end
    safeEnv.loadstring = nil  -- eksplisit: tidak ada load di sandbox
    local hasSetfenv = (setfenv ~= nil)
    local hasHook = (debug ~= nil and debug.sethook ~= nil)
    function ctx.sandboxRun(code)
        local chunk, err
        if hasSetfenv then
            chunk, err = (loadstring or load)(code, "=sandbox")
            if not chunk then return nil, "loadstring: " .. tostring(err) end
            setfenv(chunk, safeEnv)
        else
            chunk, err = load(code, "=sandbox", "t", safeEnv)
            if not chunk then return nil, "load: " .. tostring(err) end
        end
        -- batas instruksi: cegah decoder jahat menggantung browser
        if hasHook then
            local steps = 0
            debug.sethook(function()
                steps = steps + 1
                if steps > 2000 then error("sandbox: batas instruksi terlampaui", 0) end
            end, "", 200000)
        end
        local results = { pcall(chunk) }
        if hasHook then debug.sethook() end
        if not results[1] then
            return nil, "runtime: " .. tostring(results[2])
        end
        return results, nil
    end

    return ctx
end

-- ------------------------------------------------------- pemindai struktur --
-- Tokenizer ringan + pelacak blok untuk mendeteksi kegagalan parse akibat
-- teks terpotong saat menyalin (biasanya satu 'end' hilang).
-- Mengembalikan:
--   offset, kind  (anomali ditemukan)  -- kind: 'else'|'extra_end'
--   nil, 'deficit', stackInfo          -- ada blok tak tertutup di EOF
local function scanBlocks(code)
    local stack = {}
    local i, n = 1, #code
    while i <= n do
        local c = code:sub(i, i)
        if c == '-' and code:sub(i + 1, i + 1) == '-' then
            local j = i + 2
            if code:sub(j, j) == '[' then
                local k = j + 1
                local eq = 0
                while code:sub(k, k) == '=' do eq = eq + 1; k = k + 1 end
                if code:sub(k, k) == '[' then
                    local close = ']' .. string.rep('=', eq) .. ']'
                    local e = code:find(close, k + 1, true)
                    i = e and (e + #close) or (n + 1)
                else
                    i = j
                end
                -- baris-komentar biasa jika bukan long bracket
                if i == j then
                    while i <= n and code:sub(i, i) ~= '\n' do i = i + 1 end
                end
            else
                while i <= n and code:sub(i, i) ~= '\n' do i = i + 1 end
            end
        elseif c == '"' or c == "'" then
            local j = i + 1
            while j <= n do
                local cj = code:sub(j, j)
                if cj == '\\' then j = j + 2
                elseif cj == c or cj == '\n' then break
                else j = j + 1 end
            end
            i = j + 1
        elseif c == '[' then
            local k = i + 1
            local eq = 0
            while code:sub(k, k) == '=' do eq = eq + 1; k = k + 1 end
            if code:sub(k, k) == '[' then
                local close = ']' .. string.rep('=', eq) .. ']'
                local e = code:find(close, k + 1, true)
                i = e and (e + #close) or (n + 1)
            else
                i = i + 1
            end
        elseif c:match('[%a_]') then
            local j = i
            while j <= n and code:sub(j, j):match('[%w_]') do j = j + 1 end
            local w = code:sub(i, j - 1)
            if w == 'if' or w == 'do' or w == 'function' or w == 'repeat' then
                stack[#stack + 1] = { kind = w, elsed = false }
            elseif w == 'else' or w == 'elseif' then
                local top = stack[#stack]
                if not top or top.kind ~= 'if' or (top.elsed and w == 'else') or (top.elsed and w == 'elseif') then
                    return i, w
                end
                if w == 'else' then top.elsed = true end
            elseif w == 'until' then
                local top = stack[#stack]
                if not top or top.kind ~= 'repeat' then
                    return i, w
                end
                stack[#stack] = nil
            elseif w == 'end' then
                stack[#stack] = nil
            end
            i = j
        else
            i = i + 1
        end
    end
    return nil, 'deficit', #stack
end

-- Bangun kandidat perbaikan untuk anomali pada offset T dan uji parse.
-- Kembalikan kode yang sudah diperbaiki, atau nil.
local function tryRepair(code, Parser, Enums)
    local offset, kind, depth = scanBlocks(code)
    local cands = {}

    local function addInsert(pos)
        cands[#cands + 1] = code:sub(1, pos - 1) .. ' end ' .. code:sub(pos)
    end

    if kind == 'else' or kind == 'elseif' then
        addInsert(offset)
        -- cari hingga 4 token 'end' sebelum anomali, sisipkan di dekat run tsb
        local found = 0
        local i = offset - 1
        while i > 0 and found < 4 do
            local c = code:sub(i, i)
            if c:match('[%w_]') then
                local j = i
                while j > 0 and code:sub(j, j):match('[%w_]') do j = j - 1 end
                local w = code:sub(j + 1, i)
                if w == 'end' then
                    found = found + 1
                    addInsert(j + 1)      -- sebelum 'end' ini
                    addInsert(i + 1)      -- sesudah 'end' ini
                end
                i = j
            else
                i = i - 1
            end
        end
    elseif kind == 'extra_end' then
        return nil  -- tidak bisa diperbaiki otomatis
    elseif kind == 'deficit' then
        -- blok tak tertutup: coba sisip di akhir & sebelum beberapa 'end' terakhir
        addInsert(#code + 1)
        local found = 0
        local i = #code
        while i > 0 and found < 3 do
            local c = code:sub(i, i)
            if c:match('[%w_]') then
                local j = i
                while j > 0 and code:sub(j, j):match('[%w_]') do j = j - 1 end
                local w = code:sub(j + 1, i)
                if w == 'end' then
                    found = found + 1
                    addInsert(j + 1)
                end
                i = j
            else
                i = i - 1
            end
        end
    else
        return nil
    end

    local seen = {}
    for _, cand in ipairs(cands) do
        if not seen[cand] and #cand ~= #code then
            seen[cand] = true
            local ok = pcall(function()
                local p = Parser:new({ LuaVersion = Enums.LuaVersion.Lua51 })
                p.disableLog = true
                p:parse(cand)
            end)
            if ok then
                return cand, kind
            end
        end
    end
    return nil, kind
end

-- --------------------------------------------------------------- pipeline --
local function runPipeline(code, ctx)
    local report = ctx.report
    local ast = ctx.parse(code)

    -- fase 1: unwrap IIFE
    local unwrap = loadPass("unwrap")
    local n = unwrap.apply(ctx, ast)
    if n > 0 then
        ctx.markStep("WrapInFunction-dibuka")
        ctx.log("unwrap IIFE: " .. n .. " lapis")
    end

    -- fase 2: devirtualisasi VM
    if not ctx.opts.keepVM then
        local vm = loadPass("vm")
        local layers = 0
        while true do
            ctx.vmOutput = nil
            local res = vm.apply(ctx, ast)
            if not res then break end
            layers = layers + 1
            ast = ctx.parse(res)
            ctx.log("devirtualisasi VM lapis " .. layers .. " selesai")
        end
        ctx.vmOutput = layers > 0
        if layers > 0 then
            ctx.markStep("Vmify-devirtualisasi (" .. layers .. " lapis)")
            report.vm_layers = layers
        end
    end

    -- versi runnable: hasil devirtualisasi VM tanpa strukturisasi --
    -- bentuk ini terbukti berjalan (urutan blok asli); dipakai bila versi
    -- terstruktur menabrak pemeriksaan anti-tamper saat dijalankan
    if ctx.vmOutput then
        ctx.preStructText = ctx.unparse(ast, false)
    end

    -- fase 2b: strukturisasi dispatch -> if/while/return per fungsi
    if ctx.vmOutput then
        local okS, stz = pcall(loadPass, "structurize")
        if okS and stz then
            local ok2, n = pcall(stz.apply, ctx, ast)
            if ok2 and n and n > 0 then
                ctx.log("strukturisasi: " .. n .. " fungsi dipulihkan")
            elseif not ok2 then
                ctx.warn("strukturisasi gagal: " .. tostring(n))
            end
        end
    end

    -- fase 3: pass non-VM sampai fixpoint
    local fold   = loadPass("fold")
    local inline = loadPass("inline")
    local pl     = loadPass("proxify")
    local ca     = loadPass("constarray")
    local ss     = loadPass("splitstrings")
    local es     = loadPass("encstrings")
    local at     = loadPass("antitamper")

    for iter = 1, 12 do
        local changed = false
        local c1 = fold.apply(ctx, ast)
        local c2 = pl.apply(ctx, ast)
        local c3 = ca.apply(ctx, ast)
        local c3b = ss.apply(ctx, ast)
        local c4b = 0
        if ctx.vmOutput then
            local okO, ro = pcall(loadPass, "runoracle")
            if okO and ro then
                c4b = ro.apply(ctx, ast) or 0
            end
        end
        local c4 = es.apply(ctx, ast)
        local c5 = ctx.opts.stripAntiTamper and at.apply(ctx, ast) or 0
        local c6 = ctx.vmOutput and inline.apply(ctx, ast) or 0
        changed = (c1 + c2 + c3 + c3b + c4 + c4b + c5 + c6) > 0
        ctx.log(string.format(
            "iterasi %d: fold=%d proxify=%d constarray=%d split=%d encstr=%d oracle=%d antitamper=%d inline=%d",
            iter, c1, c2, c3, c3b, c4, c4b, c5, c6))
        if not changed then break end
    end

    -- fase 4: rename
    if ctx.opts.rename then
        local rn = loadPass("rename")
        rn.apply(ctx, ast)
        ctx.markStep("rename-variabel")
    end

    return ctx.unparse(ast, true), ctx.unparse(ast, false)
end

-- ------------------------------------------------------------------- API ---
local M = { version = "1.1-web" }

function M.run(code, optsJson)
    local report = {
        steps = {},
        strings_decrypted = 0,
        constants_recovered = 0,
        vm_functions = 0,
        vm_blocks = 0,
        antitamper_removed = false,
        warnings = {},
    }
    local logs = {}
    local function log(msg) logs[#logs+1] = msg end

    local ok, a, b, c, d, e2 = pcall(function()
        local ctx = buildCtx(report, log)
        -- opsi: string "key=value;key=value" (true/false)
        local o = {}
        if optsJson and optsJson ~= "" then
            for k, v in optsJson:gmatch("(%w+)=(%w+)") do
                if v == "true" then o[k] = true
                elseif v == "false" then o[k] = false end
            end
        end
        local wantFix = (o.autofix ~= false)
        if o.keepVM ~= nil then ctx.opts.keepVM = o.keepVM and true or false end
        if o.rename ~= nil then ctx.opts.rename = o.rename and true or false end
        if o.stripAntiTamper ~= nil then
            ctx.opts.stripAntiTamper = o.stripAntiTamper and true or false
        end

        if not code or #code == 0 then error("kode kosong", 0) end
        ctx.originalCode = code -- utk oracle runtime (file asli dijamin jalan)
        local okParse = pcall(function()
            Parser:new({ LuaVersion = Enums.LuaVersion.Lua51 }):parse(code)
        end)
        local autofixed = false
        if not okParse and wantFix then
            log("parse gagal -- mencoba perbaikan otomatis (teks mungkin terpotong saat menyalin)")
            local fixed = tryRepair(code, Parser, Enums)
            if fixed then
                code = fixed
                autofixed = true
                log("perbaikan otomatis berhasil: disisipkan 'end' yang hilang")
            end
        end
        local r1, r2 = runPipeline(code, ctx)
        return r1, r2, autofixed, code, ctx.preStructText
    end)

    if not ok then
        local err = tostring(a)
        local hint = ""
        if err:find("expected") or err:find("unexpected") or err:find("parse") then
            hint = " (kemungkinan kode tidak lengkap/terpotong saat menyalin)"
        end
        return jsonEncode({
            ok = false,
            err = err .. hint,
            logs = table.concat(logs, "\n"),
        })
    end

    local readable, runnableSingle, autofixed, fixedCode = a, b, c, d
    local runnableVM = e2 or runnableSingle
    return jsonEncode({
        ok = true,
        readable = readable,
        runnable = runnableVM,
        runnable_struct = runnableSingle,
        changed = (#report.steps > 0),
        autofixed = autofixed and true or false,
        report_strings = report.strings_decrypted,
        report_constants = report.constants_recovered,
        report_vmf = report.vm_functions,
        report_vmb = report.vm_blocks,
        report_at = report.antitamper_removed,
        report_steps = report.steps,
        report_warnings = report.warnings,
        logs = table.concat(logs, "\n"),
    })
end

DEOBF = M
return M
]==]

-- fallback global arg (config.lua memakai pairs(arg))
if not arg then arg = {} end
-- register preload
for k, v in pairs(FILES) do
  package.preload[k] = function()
    local f = assert((loadstring or load)(v, "@" .. k))
    return f()
  end
end
-- 5.2+ compat: visitast memakai global unpack
if not unpack and table.unpack then unpack = table.unpack end
-- muat web_api (juga register module preload utk konsistensi)
package.preload["web_api"] = function()
  local f = assert((loadstring or load)(FILES["web_api"], "@web_api.lua"))
  return f()
end
assert((loadstring or load)(FILES["web_api"], "@web_api.lua"))()
