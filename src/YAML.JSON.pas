unit YAML.JSON;

{ YAML <-> JSON, through fcl-json (ships with FPC).

  YAML -> JSON
    - Aliases are expanded; MaxAliasExpansion stops "billion laughs" input.
    - '<<' merge keys are applied: merged keys appear where '<<' was written,
      and the mapping's own keys win.
    - Keys become strings in canonical form: 1 -> "1", 0x1F -> "31", ~ -> "null".
    - No JSON form, so EYAMLException: collection keys, recursive aliases, .inf, .nan.
  JSON -> YAML
    - Objects become block mappings, arrays block sequences; key order is kept. }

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

{ Converts JSON text to YAML text
  @param AJSON The JSON text
  @returns Block-style YAML, ending with a line break
  @raises EYAMLException on invalid JSON }
function JSONTextToYAML(const AJSON: string): string;

implementation

uses
  SysUtils, Classes, Math, jsonparser, YAML.Resolver, YAML.Composer, YAML.Serializer;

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
            TYAMLMapping(Result).Add(FromJSONText(TJSONObject(AData).Names[I]), JSONToYAML(AData.Items[I]));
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

{ FPC 3.2.2's JSON scanner cuts the second of two adjacent \uXXXX escapes
  short ("\u65e5\u672c" loses bytes). Non-ASCII escapes are decoded here to
  raw UTF-8, which is valid inside JSON strings, before fcl-json reads the text }
function DecodeUnicodeEscapes(const AJSON: string): string;
var
  Output: TYAMLTextBuffer;
  I, Next, Len: Integer;
  InString: Boolean;
  CodePoint, Low: Cardinal;

  function Hex4(AAt: Integer; out AValue: Cardinal): Boolean;
  var
    K: Integer;
  begin
    AValue := 0;
    Result := AAt + 3 <= Len;
    if not Result then
      Exit;
    for K := AAt to AAt + 3 do
      case AJSON[K] of
        '0'..'9': AValue := AValue * 16 + Cardinal(Ord(AJSON[K]) - Ord('0'));
        'a'..'f': AValue := AValue * 16 + Cardinal(Ord(AJSON[K]) - Ord('a') + 10);
        'A'..'F': AValue := AValue * 16 + Cardinal(Ord(AJSON[K]) - Ord('A') + 10);
      else
        Exit(False);
      end;
  end;

begin
  Output := Default(TYAMLTextBuffer);
  Len := Length(AJSON);
  InString := False;
  I := 1;
  while I <= Len do
  begin
    if AJSON[I] = '"' then
      InString := not InString
    else if InString and (AJSON[I] = '\') and (I < Len) then
    begin
      if (AJSON[I + 1] = 'u') and Hex4(I + 2, CodePoint) and (CodePoint >= $80) then
      begin
        Next := I + 6;
        if (CodePoint >= $D800) and (CodePoint <= $DBFF) and (Next + 5 <= Len) and
          (AJSON[Next] = '\') and (AJSON[Next + 1] = 'u') and Hex4(Next + 2, Low) and
          (Low >= $DC00) and (Low <= $DFFF) then
        begin
          CodePoint := $10000 + ((CodePoint - $D800) shl 10) + (Low - $DC00);
          Inc(Next, 6);
        end;
        if (CodePoint < $D800) or (CodePoint > $DFFF) then
        begin
          Output.AddCodePoint(CodePoint);
          I := Next;
          Continue;
        end;
      end;
      { Any other escape is copied whole, so an escaped quote stays inside the string }
      Output.AddBytes(AJSON, I, 2);
      Inc(I, 2);
      Continue;
    end;
    Output.Add(AJSON[I]);
    Inc(I);
  end;
  Result := Output.Text;
end;

function JSONTextToYAML(const AJSON: string): string;
var
  Data: TJSONData;
  Node: TYAMLNode;
begin
  try
    Data := GetJSON(ToJSONText(DecodeUnicodeEscapes(AJSON)));
  except
    on E: EYAMLException do
      raise;
    on E: Exception do
      raise EYAMLException.Create('invalid JSON: ' + E.Message);
  end;
  try
    Node := JSONToYAML(Data);
    try
      Result := SerializeYAMLNode(Node, DefaultYAMLEmitOptions);
    finally
      Node.Free;
    end;
  finally
    Data.Free;
  end;
end;

end.
