unit YAML.JSON;

{ YAML <-> JSON, through fcl-json (ships with FPC).

  YAML -> JSON
    - Aliases are expanded; MaxAliasExpansion stops "billion laughs" input.
    - '<<' merge keys are applied: merged keys appear where '<<' was written,
      and the mapping's own keys win.
    - Keys become strings in canonical form: 1 -> "1", 0x1F -> "31", ~ -> "null".
    - No JSON form, so EYAMLException: collection keys, recursive aliases, .inf, .nan.
  JSON -> YAML
    - Objects become block mappings, arrays block sequences; key order is kept.
    - JSON text is read here, not by fcl-json, so no code page conversion can
      touch it: strict RFC 8259, numbers keep their digits, "<<" stays a key. }

{$mode objfpc}{$H+}{$J-}

interface

uses
  fpjson, YAML.Types;

type
  { Options for YAML -> JSON. Start from DefaultYAMLJSONOptions. }
  TYAMLJSONOptions = record
    { Spaces per nesting level; default 2. 0 writes everything on one line }
    Indent: Integer;
    { Most values that expanding aliases may add; default 1,000,000, 0 means no limit }
    MaxAliasExpansion: Int64;
  end;

{ The default options: indent 2, at most 1,000,000 values from aliases
  @returns The options record }
function DefaultYAMLJSONOptions: TYAMLJSONOptions;

{ Converts a node to JSON text
  @param ANode The node, usually Document.Root
  @returns JSON text without a final line break
  @raises EYAMLException if the node has no JSON form or aliases expand past the limit }
function YAMLToJSON(ANode: TYAMLNode): string; overload;
function YAMLToJSON(ANode: TYAMLNode; const AOptions: TYAMLJSONOptions): string; overload;

{ Converts a node to fcl-json data
  @param ANode The node
  @returns The data; the caller frees it
  @raises EYAMLException if the node has no JSON form or aliases expand past the limit }
function YAMLToJSONData(ANode: TYAMLNode): TJSONData; overload;
function YAMLToJSONData(ANode: TYAMLNode; const AOptions: TYAMLJSONOptions): TJSONData; overload;

{ Converts a single-document YAML text to JSON text
  @param AYAML The YAML text
  @returns JSON text, indented by 2
  @raises EYAMLParserException on invalid YAML
  @raises EYAMLException if the document has no JSON form }
function YAMLTextToJSON(const AYAML: RawByteString): string;

{ Converts fcl-json data to a node
  @param AData The data
  @returns The node; the caller owns it }
function JSONToYAML(AData: TJSONData): TYAMLNode;

{ Converts JSON text to YAML text. The text is read by yaml-fp itself, strictly
  to RFC 8259, with no code page conversions: numbers keep their digits, and a
  "<<" member stays an ordinary key
  @param AJSON The JSON text: UTF-8, or UTF-16/32 with or without a BOM
  @returns Block-style YAML, ending with a line break
  @raises EYAMLException on invalid JSON, a duplicate key or nesting deeper than 512 }
function JSONTextToYAML(const AJSON: string): string;

implementation

uses
  SysUtils, Classes, Math, YAML.Reader, YAML.Resolver, YAML.Composer, YAML.Serializer;

{ fcl-json keeps text in UTF8String; yaml-fp keeps UTF-8 bytes in string.
  Relabel the bytes instead of letting the RTL convert them. }

function ToJSONText(const AText: string): TJSONStringType;
var
  Bytes: RawByteString;
begin
  Bytes := AText;
  SetCodePage(Bytes, CP_UTF8, False);
  Result := Bytes;
end;

function FromJSONText(const AText: TJSONStringType): string;
var
  Bytes: RawByteString;
begin
  Bytes := AText;
  SetCodePage(Bytes, DefaultSystemCodePage, False);
  Result := Bytes;
end;

function PositionOf(ANode: TYAMLNode): string;
begin
  if ANode.Line > 0 then
    Result := Format(' at line %d, column %d', [ANode.Line, ANode.Column])
  else
    Result := '';
end;

function DefaultYAMLJSONOptions: TYAMLJSONOptions;
begin
  Result := Default(TYAMLJSONOptions);
  Result.Indent := 2;
  Result.MaxAliasExpansion := 1000000;
end;

{ ---------------------------------------------------------------------------
  YAML -> fcl-json
  --------------------------------------------------------------------------- }

type
  TConverter = class
  private
    FOptions: TYAMLJSONOptions;
    FAliasDepth: Integer;   // > 0 while converting the target of an alias
    FExpanded: Int64;       // values added by aliases so far
    FOpen: array of TYAMLNode;  // collections being converted, to catch cycles
    FOpenCount: Integer;
    function KeyText(AKey: TYAMLNode): string;
    function ConvertScalar(AScalar: TYAMLScalar): TJSONData;
    function ConvertSequence(ASequence: TYAMLSequence): TJSONData;
    function ConvertMapping(AMapping: TYAMLMapping): TJSONData;
    procedure MergeInto(AObject: TJSONObject; ASource: TYAMLNode; AOwnKeys: TStringList);
  public
    constructor Create(const AOptions: TYAMLJSONOptions);
    function Convert(ANode: TYAMLNode): TJSONData;
  end;

constructor TConverter.Create(const AOptions: TYAMLJSONOptions);
begin
  inherited Create;
  FOptions := AOptions;
end;

function TConverter.Convert(ANode: TYAMLNode): TJSONData;
var
  I: Integer;
begin
  if ANode is TYAMLAlias then
  begin
    Inc(FAliasDepth);
    try
      Result := Convert(TYAMLAlias(ANode).Target);
    finally
      Dec(FAliasDepth);
    end;
    Exit;
  end;

  if FAliasDepth > 0 then
  begin
    Inc(FExpanded);
    if (FOptions.MaxAliasExpansion > 0) and (FExpanded > FOptions.MaxAliasExpansion) then
      raise EYAMLException.CreateFmt('aliases expand to more than %d values; ' +
        'raise TYAMLJSONOptions.MaxAliasExpansion if this input is trusted', [FOptions.MaxAliasExpansion]);
  end;

  if ANode is TYAMLScalar then
    Exit(ConvertScalar(TYAMLScalar(ANode)));

  for I := 0 to FOpenCount - 1 do
    if FOpen[I] = ANode then
      raise EYAMLException.CreateFmt('a recursive alias has no JSON form%s', [PositionOf(ANode)]);
  if FOpenCount = Length(FOpen) then
    SetLength(FOpen, FOpenCount * 2 + 16);
  FOpen[FOpenCount] := ANode;
  Inc(FOpenCount);
  try
    if ANode is TYAMLSequence then
      Result := ConvertSequence(TYAMLSequence(ANode))
    else
      Result := ConvertMapping(TYAMLMapping(ANode));
  finally
    Dec(FOpenCount);
  end;
end;

function TConverter.KeyText(AKey: TYAMLNode): string;
var
  Key: TYAMLScalar;
  Int: Int64;
  Float: Double;
  Bool: Boolean;
begin
  if not (AKey.Resolved is TYAMLScalar) then
    raise EYAMLException.CreateFmt('a JSON key must be a scalar; found a %s%s',
      [LowerCase(Copy(AKey.Resolved.ClassName, 6, MaxInt)), PositionOf(AKey)]);
  Key := TYAMLScalar(AKey.Resolved);
  Result := Key.Value;
  case Key.ScalarKind of
    yskNull:
      Result := 'null';
    yskBoolean:
      if YAMLTextToBoolean(Key.Value, Bool) then
        Result := BoolToStr(Bool, 'true', 'false');
    yskInteger:
      if YAMLTextToInteger(Key.Value, Int) then
        Result := IntToStr(Int);
    yskFloat:
      if YAMLTextToFloat(Key.Value, Float) then
        Result := YAMLFloatToText(Float);
  end;
end;

function TConverter.ConvertScalar(AScalar: TYAMLScalar): TJSONData;
var
  Int: Int64;
  Big: QWord;
  Float: Double;
  Bool: Boolean;
begin
  case AScalar.ScalarKind of
    yskNull:
      Exit(TJSONNull.Create);
    yskBoolean:
      if YAMLTextToBoolean(AScalar.Value, Bool) then
        Exit(TJSONBoolean.Create(Bool));
    yskInteger:
      if YAMLTextToInteger(AScalar.Value, Int) then
        Exit(TJSONInt64Number.Create(Int))
      else if TryStrToQWord(AScalar.Value, Big) then
        Exit(TJSONQWordNumber.Create(Big))
      else if YAMLTextToFloat(AScalar.Value, Float) then
        Exit(TJSONFloatNumber.Create(Float));
    yskFloat:
      if YAMLTextToFloat(AScalar.Value, Float) then
      begin
        if IsNan(Float) or IsInfinite(Float) then
          raise EYAMLException.CreateFmt('JSON has no value for %s%s', [AScalar.Value, PositionOf(AScalar)]);
        Exit(TJSONFloatNumber.Create(Float));
      end;
  end;
  { Strings, and typed scalars whose text does not convert }
  Result := TJSONString.Create(ToJSONText(AScalar.Value));
end;

function TConverter.ConvertSequence(ASequence: TYAMLSequence): TJSONData;
var
  I: Integer;
begin
  Result := TJSONArray.Create;
  try
    for I := 0 to ASequence.Count - 1 do
      TJSONArray(Result).Add(Convert(ASequence[I]));
  except
    Result.Free;
    raise;
  end;
end;

{ Moves the members of a merged mapping that the target lacks and does not set itself }
procedure TConverter.MergeInto(AObject: TJSONObject; ASource: TYAMLNode; AOwnKeys: TStringList);
var
  Source: TJSONData;
  Name: TJSONStringType;
  I: Integer;
begin
  if not (ASource.Resolved is TYAMLMapping) then
    Exit;
  Source := Convert(ASource);
  try
    for I := 0 to TJSONObject(Source).Count - 1 do
    begin
      Name := TJSONObject(Source).Names[I];
      if (AObject.IndexOfName(Name) < 0) and (AOwnKeys.IndexOf(FromJSONText(Name)) < 0) then
        AObject.Add(Name, TJSONObject(Source).Items[I].Clone);
    end;
  finally
    Source.Free;
  end;
end;

function TConverter.ConvertMapping(AMapping: TYAMLMapping): TJSONData;
var
  OwnKeys: TStringList;
  Value: TYAMLNode;
  Key: string;
  I, J: Integer;
begin
  Result := TJSONObject.Create;
  OwnKeys := nil;
  try
    { With merge keys, find the keys the mapping sets itself: they win }
    if AMapping.MergeKeys then
    begin
      OwnKeys := TStringList.Create;
      OwnKeys.Sorted := True;
      OwnKeys.CaseSensitive := True;
      OwnKeys.Duplicates := dupIgnore;
      for I := 0 to AMapping.Count - 1 do
        if not IsYAMLMergeKey(AMapping.Keys[I]) then
          OwnKeys.Add(KeyText(AMapping.Keys[I]));
    end;

    for I := 0 to AMapping.Count - 1 do
      if (OwnKeys <> nil) and IsYAMLMergeKey(AMapping.Keys[I]) then
      begin
        Value := AMapping.Values[I];
        if Value.Resolved is TYAMLSequence then
        begin
          { '<<: [*a, *b]': earlier mappings win; aliases inside still count }
          for J := 0 to TYAMLSequence(Value.Resolved).Count - 1 do
            MergeInto(TJSONObject(Result), TYAMLSequence(Value.Resolved)[J], OwnKeys);
        end
        else
          MergeInto(TJSONObject(Result), Value, OwnKeys);
      end
      else
      begin
        { The key first: a key with no JSON form must raise before the value exists }
        Key := KeyText(AMapping.Keys[I]);
        { A repeated key replaces the earlier value in place }
        TJSONObject(Result).Elements[Key] := Convert(AMapping.Values[I]);
      end;
  except
    OwnKeys.Free;
    Result.Free;
    raise;
  end;
  OwnKeys.Free;
end;

function YAMLToJSONData(ANode: TYAMLNode; const AOptions: TYAMLJSONOptions): TJSONData;
var
  Converter: TConverter;
begin
  Converter := TConverter.Create(AOptions);
  try
    Result := Converter.Convert(ANode);
  finally
    Converter.Free;
  end;
end;

function YAMLToJSONData(ANode: TYAMLNode): TJSONData;
begin
  Result := YAMLToJSONData(ANode, DefaultYAMLJSONOptions);
end;

{ ---------------------------------------------------------------------------
  fcl-json -> text. Floats use the shortest exact form (1.5, 1e-07), unlike
  fcl-json's own writer (1.5000000000000000E+000).
  --------------------------------------------------------------------------- }

procedure WriteJSONString(var AOut: TYAMLTextBuffer; const AText: string);
var
  I: Integer;
  C: Char;
begin
  AOut.Add('"');
  I := 1;
  while I <= Length(AText) do
  begin
    C := AText[I];
    case C of
      '"': AOut.Add('\"');
      '\': AOut.Add('\\');
      #8: AOut.Add('\b');
      #9: AOut.Add('\t');
      #10: AOut.Add('\n');
      #12: AOut.Add('\f');
      #13: AOut.Add('\r');
      #0..#7, #11, #14..#31: AOut.Add(Format('\u%.4x', [Ord(C)]));
    else
      { U+2028 and U+2029 are valid JSON but break JavaScript string literals }
      if (C = #$E2) and (I + 2 <= Length(AText)) and (AText[I + 1] = #$80) and
        (AText[I + 2] in [#$A8, #$A9]) then
      begin
        if AText[I + 2] = #$A8 then
          AOut.Add('\u2028')
        else
          AOut.Add('\u2029');
        Inc(I, 2);
      end
      else
        AOut.Add(C);
    end;
    Inc(I);
  end;
  AOut.Add('"');
end;

procedure WriteJSON(var AOut: TYAMLTextBuffer; AData: TJSONData; AIndent, ALevel: Integer);

  procedure NewLine(ALevel: Integer);
  begin
    if AIndent > 0 then
    begin
      AOut.Add(#10);
      AOut.Add(StringOfChar(' ', AIndent * ALevel));
    end;
  end;

var
  I: Integer;
begin
  case AData.JSONType of
    jtNull:
      AOut.Add('null');
    jtBoolean:
      if AData.AsBoolean then
        AOut.Add('true')
      else
        AOut.Add('false');
    jtNumber:
      case TJSONNumber(AData).NumberType of
        ntFloat:
          begin
            if IsNan(AData.AsFloat) or IsInfinite(AData.AsFloat) then
              raise EYAMLException.Create('JSON has no value for an infinite or NaN number');
            AOut.Add(YAMLFloatToText(AData.AsFloat));
          end;
        ntQWord:
          AOut.Add(IntToStr(AData.AsQWord));
      else
        AOut.Add(IntToStr(AData.AsInt64));
      end;
    jtString:
      WriteJSONString(AOut, FromJSONText(AData.AsString));
    jtArray:
      begin
        AOut.Add('[');
        for I := 0 to AData.Count - 1 do
        begin
          if I > 0 then
            AOut.Add(',');
          NewLine(ALevel + 1);
          WriteJSON(AOut, AData.Items[I], AIndent, ALevel + 1);
        end;
        if AData.Count > 0 then
          NewLine(ALevel);
        AOut.Add(']');
      end;
    jtObject:
      begin
        AOut.Add('{');
        for I := 0 to AData.Count - 1 do
        begin
          if I > 0 then
            AOut.Add(',');
          NewLine(ALevel + 1);
          WriteJSONString(AOut, FromJSONText(TJSONObject(AData).Names[I]));
          if AIndent > 0 then
            AOut.Add(': ')
          else
            AOut.Add(':');
          WriteJSON(AOut, AData.Items[I], AIndent, ALevel + 1);
        end;
        if AData.Count > 0 then
          NewLine(ALevel);
        AOut.Add('}');
      end;
  end;
end;

function YAMLToJSON(ANode: TYAMLNode; const AOptions: TYAMLJSONOptions): string;
var
  Data: TJSONData;
  Output: TYAMLTextBuffer;
begin
  Data := YAMLToJSONData(ANode, AOptions);
  try
    Output := Default(TYAMLTextBuffer);
    WriteJSON(Output, Data, AOptions.Indent, 0);
    Result := Output.Text;
  finally
    Data.Free;
  end;
end;

function YAMLToJSON(ANode: TYAMLNode): string;
begin
  Result := YAMLToJSON(ANode, DefaultYAMLJSONOptions);
end;

function YAMLTextToJSON(const AYAML: RawByteString): string;
var
  Document: TYAMLDocument;
begin
  Document := ComposeYAML(AYAML, DefaultYAMLParseOptions);
  try
    Result := YAMLToJSON(Document.Root);
  finally
    Document.Free;
  end;
end;

{ ---------------------------------------------------------------------------
  fcl-json -> YAML
  --------------------------------------------------------------------------- }

{ A mapping key for the JSON member AName. '<<' is quoted: a JSON member of
  that name is an ordinary key, not a YAML merge key. }
function JSONKey(const AName: string): TYAMLScalar;
begin
  if AName = '<<' then
    Result := TYAMLScalar.Create(AName, yskString, yssSingleQuoted)
  else
    Result := TYAMLScalar.Create(AName);
end;

function JSONToYAML(AData: TJSONData): TYAMLNode;
var
  I: Integer;
begin
  case AData.JSONType of
    jtObject:
      begin
        Result := TYAMLMapping.Create;
        try
          for I := 0 to AData.Count - 1 do
            TYAMLMapping(Result).Add(JSONKey(FromJSONText(TJSONObject(AData).Names[I])), JSONToYAML(AData.Items[I]));
        except
          Result.Free;
          raise;
        end;
      end;
    jtArray:
      begin
        Result := TYAMLSequence.Create;
        try
          for I := 0 to AData.Count - 1 do
            TYAMLSequence(Result).Add(JSONToYAML(AData.Items[I]));
        except
          Result.Free;
          raise;
        end;
      end;
    jtString:
      Result := YAMLString(FromJSONText(AData.AsString));
    jtNumber:
      case TJSONNumber(AData).NumberType of
        ntFloat: Result := YAMLFloat(AData.AsFloat);
        ntQWord: Result := TYAMLScalar.Create(IntToStr(AData.AsQWord), yskInteger);
      else
        Result := YAMLInteger(AData.AsInt64);
      end;
    jtBoolean:
      Result := YAMLBoolean(AData.AsBoolean);
  else
    Result := YAMLNull;
  end;
end;

{ ---------------------------------------------------------------------------
  JSON text -> YAML. Read here rather than by fcl-json: when the system code
  page is not UTF-8, fcl-json passes strings through UnicodeString, which
  loses characters on Unix programs without the cwstring unit.
  --------------------------------------------------------------------------- }

type
  { Reads RFC 8259 JSON text straight into nodes, byte for byte }
  TJSONTextReader = class
  private
    FText: string;
    FPos: Integer;
    FLen: Integer;
    FDepth: Integer;
    FBuffer: TYAMLTextBuffer;
    procedure Fail(const AWhat: string);
    function Peek: Char; inline;
    procedure SkipSpace;
    procedure Expect(AChar: Char);
    procedure ReadWord(const AWord: string);
    procedure Enter;
    function ReadValue: TYAMLNode;
    function ReadObject: TYAMLMapping;
    function ReadArray: TYAMLSequence;
    function ReadString: string;
    function ReadNumber: TYAMLScalar;
  public
    constructor Create(const AText: string);
    { @returns The one value the text holds; the caller owns it }
    function ReadDocument: TYAMLNode;
  end;

constructor TJSONTextReader.Create(const AText: string);
begin
  inherited Create;
  FText := AText;
  FLen := Length(AText);
  FPos := 1;
end;

{ Raises 'invalid JSON: <what> at line L, column C' }
procedure TJSONTextReader.Fail(const AWhat: string);
var
  I, Line, Column: Integer;
begin
  Line := 1;
  Column := 1;
  for I := 1 to Min(FPos, FLen + 1) - 1 do
    if FText[I] = #10 then
    begin
      Inc(Line);
      Column := 1;
    end
    else if (Ord(FText[I]) and $C0) <> $80 then  // count characters, not bytes
      Inc(Column);
  raise EYAMLException.CreateFmt('invalid JSON: %s at line %d, column %d', [AWhat, Line, Column]);
end;

function TJSONTextReader.Peek: Char;
begin
  if FPos <= FLen then
    Result := FText[FPos]
  else
    Result := #0;
end;

procedure TJSONTextReader.SkipSpace;
begin
  while (FPos <= FLen) and (FText[FPos] in [' ', #9, #10, #13]) do
    Inc(FPos);
end;

procedure TJSONTextReader.Expect(AChar: Char);
begin
  SkipSpace;
  if Peek <> AChar then
    Fail(Format('expected "%s"', [AChar]));
  Inc(FPos);
end;

procedure TJSONTextReader.ReadWord(const AWord: string);
begin
  if Copy(FText, FPos, Length(AWord)) <> AWord then
    Fail(Format('expected %s', [AWord]));
  Inc(FPos, Length(AWord));
end;

{ Called on entering an object or array; Dec(FDepth) on leaving it }
procedure TJSONTextReader.Enter;
begin
  Inc(FDepth);
  if FDepth > DefaultYAMLParseOptions.MaxDepth then
    Fail(Format('nesting deeper than %d levels', [DefaultYAMLParseOptions.MaxDepth]));
end;

function TJSONTextReader.ReadDocument: TYAMLNode;
begin
  Result := ReadValue;
  SkipSpace;
  if FPos <= FLen then
  begin
    Result.Free;
    Fail('unexpected text after the value');
  end;
end;

function TJSONTextReader.ReadValue: TYAMLNode;
begin
  Result := nil;
  SkipSpace;
  case Peek of
    '{': Result := ReadObject;
    '[': Result := ReadArray;
    '"': Result := YAMLString(ReadString);
    '-', '0'..'9': Result := ReadNumber;
    't':
      begin
        ReadWord('true');
        Result := YAMLBoolean(True);
      end;
    'f':
      begin
        ReadWord('false');
        Result := YAMLBoolean(False);
      end;
    'n':
      begin
        ReadWord('null');
        Result := YAMLNull;
      end;
    #0: Fail('expected a value, found the end of the text');
  else
    Fail(Format('expected a value, found "%s"', [Peek]));
  end;
end;

function TJSONTextReader.ReadObject: TYAMLMapping;
var
  Key: string;
  Keys: TStringList;  // a sorted index once an object grows, for the duplicate check
  Value: TYAMLNode;
  I: Integer;
begin
  Enter;
  Inc(FPos);  // '{'
  Result := TYAMLMapping.Create;
  Keys := nil;
  try
    SkipSpace;
    if Peek = '}' then
      Inc(FPos)
    else
      repeat
        SkipSpace;
        if Peek <> '"' then
          Fail('expected a key in double quotes');
        Key := ReadString;
        if Keys <> nil then
        begin
          if Keys.IndexOf(Key) >= 0 then
            Fail(Format('duplicate key "%s"', [Key]));
          Keys.Add(Key);
        end
        else if Result.IndexOf(Key) >= 0 then
          Fail(Format('duplicate key "%s"', [Key]))
        else if Result.Count = 32 then
        begin
          Keys := TStringList.Create;
          Keys.Sorted := True;
          Keys.CaseSensitive := True;
          Keys.UseLocale := False;
          for I := 0 to Result.Count - 1 do
            Keys.Add(Result.KeyText[I]);
          Keys.Add(Key);
        end;
        Expect(':');
        Value := ReadValue;
        Result.Append(JSONKey(Key), Value);
        SkipSpace;
        case Peek of
          ',': Inc(FPos);
          '}':
            begin
              Inc(FPos);
              Break;
            end;
        else
          Fail('expected "," or "}"');
        end;
      until False;
  except
    Keys.Free;
    Result.Free;
    raise;
  end;
  Keys.Free;
  Dec(FDepth);
end;

function TJSONTextReader.ReadArray: TYAMLSequence;
begin
  Enter;
  Inc(FPos);  // '['
  Result := TYAMLSequence.Create;
  try
    SkipSpace;
    if Peek = ']' then
      Inc(FPos)
    else
      repeat
        Result.Add(ReadValue);
        SkipSpace;
        case Peek of
          ',': Inc(FPos);
          ']':
            begin
              Inc(FPos);
              Break;
            end;
        else
          Fail('expected "," or "]"');
        end;
      until False;
  except
    Result.Free;
    raise;
  end;
  Dec(FDepth);
end;

function TJSONTextReader.ReadString: string;

  function Hex4: Cardinal;
  var
    K: Integer;
  begin
    Result := 0;
    if FPos + 3 > FLen then
      Fail('a \u escape needs four hex digits');
    for K := FPos to FPos + 3 do
      case FText[K] of
        '0'..'9': Result := Result * 16 + Cardinal(Ord(FText[K]) - Ord('0'));
        'a'..'f': Result := Result * 16 + Cardinal(Ord(FText[K]) - Ord('a') + 10);
        'A'..'F': Result := Result * 16 + Cardinal(Ord(FText[K]) - Ord('A') + 10);
      else
        Fail('a \u escape needs four hex digits');
      end;
    Inc(FPos, 4);
  end;

var
  Start: Integer;
  CodePoint, Low: Cardinal;
begin
  Inc(FPos);  // opening quote
  FBuffer.Clear;
  repeat
    if FPos > FLen then
      Fail('unterminated string');
    case FText[FPos] of
      '"':
        begin
          Inc(FPos);
          Break;
        end;
      '\':
        begin
          Inc(FPos);
          if FPos > FLen then
            Fail('unterminated string');
          Inc(FPos);
          case FText[FPos - 1] of
            '"', '\', '/': FBuffer.Add(FText[FPos - 1]);
            'b': FBuffer.Add(#8);
            'f': FBuffer.Add(#12);
            'n': FBuffer.Add(#10);
            'r': FBuffer.Add(#13);
            't': FBuffer.Add(#9);
            'u':
              begin
                CodePoint := Hex4;
                if (CodePoint >= $D800) and (CodePoint <= $DBFF) then
                begin
                  if (Copy(FText, FPos, 2) <> '\u') then
                    Fail('a high surrogate escape must be followed by a low one');
                  Inc(FPos, 2);
                  Low := Hex4;
                  if (Low < $DC00) or (Low > $DFFF) then
                    Fail('a high surrogate escape must be followed by a low one');
                  CodePoint := $10000 + ((CodePoint - $D800) shl 10) + (Low - $DC00);
                end
                else if (CodePoint >= $DC00) and (CodePoint <= $DFFF) then
                  Fail('a low surrogate escape without a high one');
                FBuffer.AddCodePoint(CodePoint);
              end;
          else
            Fail(Format('invalid escape "\%s"', [FText[FPos - 1]]));
          end;
        end;
      #0..#31:
        Fail('control characters in strings must be escaped');
    else
      { Copy the run up to the next quote, backslash or control character }
      Start := FPos;
      while (FPos <= FLen) and not (FText[FPos] in ['"', '\', #0..#31]) do
        Inc(FPos);
      FBuffer.AddBytes(FText, Start, FPos - Start);
    end;
  until False;
  Result := FBuffer.Text;
end;

{ -?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][-+]?[0-9]+)?, kept as written:
  integers of any size stay integers, floats keep their digits }
function TJSONTextReader.ReadNumber: TYAMLScalar;

  procedure Digits;
  begin
    if not (Peek in ['0'..'9']) then
      Fail('expected a digit');
    while Peek in ['0'..'9'] do
      Inc(FPos);
  end;

var
  Start: Integer;
  IsFloat: Boolean;
begin
  Start := FPos;
  IsFloat := False;
  if Peek = '-' then
    Inc(FPos);
  if Peek = '0' then
  begin
    Inc(FPos);
    if Peek in ['0'..'9'] then
      Fail('numbers cannot have leading zeros');
  end
  else
    Digits;
  if Peek = '.' then
  begin
    Inc(FPos);
    Digits;
    IsFloat := True;
  end;
  if Peek in ['e', 'E'] then
  begin
    Inc(FPos);
    if Peek in ['-', '+'] then
      Inc(FPos);
    Digits;
    IsFloat := True;
  end;
  if IsFloat then
    Result := TYAMLScalar.Create(Copy(FText, Start, FPos - Start), yskFloat)
  else
    Result := TYAMLScalar.Create(Copy(FText, Start, FPos - Start), yskInteger);
end;

{ Reads JSON text into a node
  @raises EYAMLException on invalid JSON }
function ReadJSONText(const AJSON: string): TYAMLNode;
var
  Text: string;
  Reader: TJSONTextReader;
begin
  try
    Text := DecodeYAMLInput(AJSON);  // UTF-8 checks; UTF-16/32 and a BOM are accepted
  except
    on E: EYAMLParserException do
      raise EYAMLException.Create('invalid JSON: ' + E.Message);
  end;
  Reader := TJSONTextReader.Create(Text);
  try
    Result := Reader.ReadDocument;
  finally
    Reader.Free;
  end;
end;

function JSONTextToYAML(const AJSON: string): string;
var
  Node: TYAMLNode;
begin
  Node := ReadJSONText(AJSON);
  try
    Result := SerializeYAMLNode(Node, DefaultYAMLEmitOptions);
  finally
    Node.Free;
  end;
end;

end.
