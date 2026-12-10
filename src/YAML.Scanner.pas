(* YAML.Scanner.pas
  Splits YAML text into tokens (YAML 1.2.2, chapters 6-9).

  The design follows libyaml's scanner: an indentation stack produces
  BLOCK-*-START / BLOCK-END tokens, and "simple keys" (implicit mapping keys)
  are remembered until a ':' confirms them, at which point a KEY token (and,
  when needed, a BLOCK-MAPPING-START) is inserted before them.

  YAML 1.2.2 behaviour beyond libyaml:
  - keys in flow mappings may span lines;
  - ':' right after a quoted scalar or flow collection is a value indicator
    in flow context ({"a":1});
  - '?', ':' and '-' start plain scalars when followed by a safe character;
  - top-level block scalars may hold content at column 0;
  - tabs are rejected where they would act as indentation;
  - comments must be separated from other tokens by whitespace.

  Most programs use the parser (later milestones) rather than this unit.
*)
unit YAML.Scanner;

{$mode objfpc}{$H+}{$J-}

interface

uses
  SysUtils, YAML.Types, YAML.Reader;

type
  { Token kinds }
  TYAMLTokenKind = (
    ytkStreamStart,
    ytkStreamEnd,
    ytkVersionDirective,    // %YAML 1.2              Major, Minor
    ytkTagDirective,        // %TAG !e! tag:x,2000:   Handle, Suffix (= prefix)
    ytkReservedDirective,   // %FOO bar               Value (= name), Suffix (= parameters)
    ytkDocumentStart,       // ---
    ytkDocumentEnd,         // ...
    ytkBlockSequenceStart,
    ytkBlockMappingStart,
    ytkBlockEnd,
    ytkFlowSequenceStart,   // [
    ytkFlowSequenceEnd,     // ]
    ytkFlowMappingStart,    // {
    ytkFlowMappingEnd,      // }
    ytkBlockEntry,          // -
    ytkFlowEntry,           // ,
    ytkKey,                 // ? or implicit
    ytkValue,               // :
    ytkAlias,               // *name                  Value
    ytkAnchor,              // &name                  Value
    ytkTag,                 // !handle!suffix         Handle, Suffix
    ytkScalar               //                        Value, Style
  );

  { One token. Fields not listed for a kind above are empty or zero.
    Tags: '!!str' gives Handle '!!', Suffix 'str'; '!local' gives '!', 'local';
    '!<uri>' gives '', 'uri'; the non-specific tag '!' gives '', '!'.
    URI escapes (%21) in tags are decoded. }
  TYAMLToken = record
    Kind: TYAMLTokenKind;
    StartMark: TYAMLMark;
    EndMark: TYAMLMark;
    Value: string;
    Handle: string;
    Suffix: string;
    Style: TYAMLScalarStyle;
    Major: Integer;
    Minor: Integer;
  end;

  { Kind and position of a token without its text: cheap to copy }
  TYAMLTokenInfo = record
    Kind: TYAMLTokenKind;
    StartMark: TYAMLMark;
    EndMark: TYAMLMark;
  end;

  { Produces tokens on demand from YAML text }
  TYAMLScanner = class
  private
    type
      TSimpleKey = record
        Possible: Boolean;
        Required: Boolean;
        TabIndented: Boolean;
        AfterTab: Boolean;
        TokenNumber: Integer;
        Line: Integer;
        Column: Integer;
        Mark: TYAMLMark;
        FlowKind: Char;   // '[' or '{' for flow levels, #0 for the block level
      end;
      TURIKind = (ukVerbatim, ukShorthand, ukPrefix);
  private
    FInput: string;
    FLen: SizeInt;
    FPos: SizeInt;          // 1-based byte index of the current character
    FLine: Integer;         // 0-based
    FColumn: Integer;       // 0-based, in characters

    FTokens: array of TYAMLToken;
    { Scratch buffers reused by the scalar scanners }
    FBuffer, FLeading, FTrailing, FSpaces: TYAMLTextBuffer;
    FHead: Integer;
    FTail: Integer;
    FTokensParsed: Integer;
    FStreamStartProduced: Boolean;
    FStreamEndProduced: Boolean;
    FDone: Boolean;
    FLastToken: TYAMLToken;

    FIndent: Integer;
    FIndents: array of Integer;
    FIndentCount: Integer;
    FFlowLevel: Integer;
    FSimpleKeys: array of TSimpleKey;
    FSimpleKeyAllowed: Boolean;

    FInDocument: Boolean;
    FLastWasJSONNode: Boolean;
    FLineHasToken: Boolean;
    FTabSeen: Boolean;
    FLeadingSpaces: Integer;
    FTokenAtLineStart: Boolean;
    FTokenTabIndented: Boolean;
    FTabInSeparation: Boolean;
    FTokenAfterTab: Boolean;

    { Characters }
    function Ch(AOffset: Integer = 0): Char; inline;
    function Mark: TYAMLMark; inline;
    procedure Advance; inline;
    procedure AdvanceBreak;
    procedure CopyChar(var ABuffer: TYAMLTextBuffer);
    procedure ReadBreak(var ABuffer: TYAMLTextBuffer);
    function AtDocumentIndicator: Boolean;
    function IsPlainSafe(AChar: Char): Boolean;
    function LineIndent: Integer;
    procedure Error(const AReason: string);
    procedure ErrorAt(const AReason: string; const AMark: TYAMLMark);

    { Token queue }
    function NewSlot: Integer;
    procedure NoteToken(AKind: TYAMLTokenKind; AStyle: TYAMLScalarStyle);
    procedure Enqueue(const AToken: TYAMLToken);
    procedure AddToken(AKind: TYAMLTokenKind; const AStart, AEnd: TYAMLMark);
    procedure InsertToken(AIndex: Integer; AKind: TYAMLTokenKind; const AMark: TYAMLMark);
    procedure FetchMoreTokens;
    procedure FetchNextToken;

    { Indentation, flow levels and simple keys }
    procedure RollIndent(AColumn, ANumber: Integer; AKind: TYAMLTokenKind; const AMark: TYAMLMark);
    procedure UnrollIndent(AColumn: Integer);
    procedure IncreaseFlowLevel(AKind: Char);
    procedure DecreaseFlowLevel;
    procedure SaveSimpleKey;
    procedure RemoveSimpleKey;
    procedure StaleSimpleKeys;
    procedure ScanToNextToken;

    { Fetchers }
    procedure FetchStreamStart;
    procedure FetchStreamEnd;
    procedure FetchDirective;
    procedure FetchDocumentIndicator(AKind: TYAMLTokenKind);
    procedure FetchFlowCollectionStart(AKind: TYAMLTokenKind);
    procedure FetchFlowCollectionEnd(AKind: TYAMLTokenKind);
    procedure FetchFlowEntry;
    procedure FetchBlockEntry;
    procedure FetchKey;
    procedure FetchValue;
    procedure FetchAnchor(AKind: TYAMLTokenKind);
    procedure FetchTag;
    procedure FetchBlockScalar(ALiteral: Boolean);
    procedure FetchFlowScalar(ASingle: Boolean);
    procedure FetchPlainScalar;

    { Scanners }
    function ScanDirective: TYAMLToken;
    function ScanVersionNumber: Integer;
    function ScanTagHandle(ADirective: Boolean): string;
    function ScanTagURI(AKind: TURIKind; const AHead: string): string;
    function ScanTag: TYAMLToken;
    function ScanAnchor(AKind: TYAMLTokenKind): TYAMLToken;
    function ScanBlockScalar(ALiteral: Boolean): TYAMLToken;
    procedure ScanBlockScalarBreaks(var AIndent: Integer; AAuto: Boolean;
      AMinIndent: Integer; var ABreaks: TYAMLTextBuffer);
    function ScanFlowScalar(ASingle: Boolean): TYAMLToken;
    procedure ScanEscape(var ABuffer: TYAMLTextBuffer);
    function ScanPlainScalar: TYAMLToken;
  public
    { The source line at AMark with a caret, for error messages }
    function Snippet(const AMark: TYAMLMark): string;
    { Creates a scanner over YAML input
      @param AInput The raw input; any encoding DecodeYAMLInput accepts
      @raises EYAMLParserException if the input is not valid UTF-8, UTF-16 or UTF-32 }
    constructor Create(const AInput: RawByteString);
    { Returns the next token without consuming it
      @raises EYAMLParserException on invalid YAML }
    function Peek: TYAMLToken;
    { Returns the kind of the next token without consuming it
      @raises EYAMLParserException on invalid YAML }
    function PeekKind: TYAMLTokenKind;
    { Returns the kind and position of the next token without consuming it
      @raises EYAMLParserException on invalid YAML }
    function PeekInfo: TYAMLTokenInfo;
    { Returns the kind and position of the next token and consumes it
      @raises EYAMLParserException on invalid YAML }
    function NextInfo: TYAMLTokenInfo;
    { Returns and consumes the next token. After STREAM-END, keeps returning STREAM-END
      @raises EYAMLParserException on invalid YAML }
    function Next: TYAMLToken;
    { Consumes the next token without returning it; faster than Next
      @raises EYAMLParserException on invalid YAML }
    procedure Skip;
  end;

{ Returns a short readable name for a token kind, e.g. 'block mapping start'
  @param AKind The token kind
  @returns The name }
function YAMLTokenKindName(AKind: TYAMLTokenKind): string;

implementation

const
  MaxSimpleKeyLength = 1024;
  TabIndentMessage = 'tab characters must not be used for indentation';
  TabSeparationMessage = 'a block collection must not start after a tab character';

function IsBreak(AChar: Char): Boolean; inline;
begin
  Result := (AChar = #10) or (AChar = #13);
end;

function IsBlank(AChar: Char): Boolean; inline;
begin
  Result := (AChar = ' ') or (AChar = #9);
end;

function IsBreakZ(AChar: Char): Boolean; inline;
begin
  Result := (AChar = #10) or (AChar = #13) or (AChar = #0);
end;

function IsBlankZ(AChar: Char): Boolean; inline;
begin
  Result := (AChar = ' ') or (AChar = #9) or (AChar = #10) or (AChar = #13) or (AChar = #0);
end;

function IsFlowIndicator(AChar: Char): Boolean; inline;
begin
  Result := AChar in [',', '[', ']', '{', '}'];
end;

function IsIndicator(AChar: Char): Boolean; inline;
begin
  Result := AChar in ['-', '?', ':', ',', '[', ']', '{', '}', '#', '&', '*', '!',
    '|', '>', '''', '"', '%', '@', '`'];
end;

function IsWordChar(AChar: Char): Boolean; inline;
begin
  Result := AChar in ['0'..'9', 'A'..'Z', 'a'..'z', '-'];
end;

function IsURIChar(AChar: Char): Boolean; inline;
begin
  Result := IsWordChar(AChar) or (AChar in ['#', ';', '/', '?', ':', '@', '&', '=',
    '+', '$', ',', '_', '.', '!', '~', '*', '''', '(', ')', '[', ']']);
end;

function IsTagChar(AChar: Char): Boolean; inline;
begin
  Result := IsURIChar(AChar) and not (AChar in ['!', ',', '[', ']', '{', '}']);
end;

function HexValue(AChar: Char): Integer; inline;
begin
  case AChar of
    '0'..'9': Result := Ord(AChar) - Ord('0');
    'A'..'F': Result := Ord(AChar) - Ord('A') + 10;
    'a'..'f': Result := Ord(AChar) - Ord('a') + 10;
  else
    Result := -1;
  end;
end;

function YAMLTokenKindName(AKind: TYAMLTokenKind): string;
begin
  case AKind of
    ytkStreamStart: Result := 'stream start';
    ytkStreamEnd: Result := 'stream end';
    ytkVersionDirective: Result := '%YAML directive';
    ytkTagDirective: Result := '%TAG directive';
    ytkReservedDirective: Result := 'reserved directive';
    ytkDocumentStart: Result := 'document start';
    ytkDocumentEnd: Result := 'document end';
    ytkBlockSequenceStart: Result := 'block sequence start';
    ytkBlockMappingStart: Result := 'block mapping start';
    ytkBlockEnd: Result := 'block end';
    ytkFlowSequenceStart: Result := '''[''';
    ytkFlowSequenceEnd: Result := ''']''';
    ytkFlowMappingStart: Result := '''{''';
    ytkFlowMappingEnd: Result := '''}''';
    ytkBlockEntry: Result := '''-''';
    ytkFlowEntry: Result := ''',''';
    ytkKey: Result := 'key';
    ytkValue: Result := 'value';
    ytkAlias: Result := 'alias';
    ytkAnchor: Result := 'anchor';
    ytkTag: Result := 'tag';
    ytkScalar: Result := 'scalar';
  else
    Result := 'token';
  end;
end;

{ TYAMLScanner: construction and public API }

constructor TYAMLScanner.Create(const AInput: RawByteString);
begin
  inherited Create;
  FInput := DecodeYAMLInput(AInput);
  FLen := Length(FInput);
  FPos := 1;
  FIndent := -1;
  SetLength(FSimpleKeys, 8);
  FSimpleKeys[0] := Default(TSimpleKey);
  SetLength(FTokens, 16);
end;

function TYAMLScanner.Peek: TYAMLToken;
begin
  if FDone then
    Exit(FLastToken);
  FetchMoreTokens;
  Result := FTokens[FHead];
end;

function TYAMLScanner.PeekKind: TYAMLTokenKind;
begin
  if FDone then
    Exit(ytkStreamEnd);
  FetchMoreTokens;
  Result := FTokens[FHead].Kind;
end;

function TYAMLScanner.PeekInfo: TYAMLTokenInfo;
begin
  if FDone then
  begin
    Result.Kind := FLastToken.Kind;
    Result.StartMark := FLastToken.StartMark;
    Result.EndMark := FLastToken.EndMark;
    Exit;
  end;
  FetchMoreTokens;
  Result.Kind := FTokens[FHead].Kind;
  Result.StartMark := FTokens[FHead].StartMark;
  Result.EndMark := FTokens[FHead].EndMark;
end;

function TYAMLScanner.NextInfo: TYAMLTokenInfo;
begin
  Result := PeekInfo;
  Skip;
end;

function TYAMLScanner.Next: TYAMLToken;
begin
  if FDone then
    Exit(FLastToken);
  FetchMoreTokens;
  { Move the token out of its slot rather than copy its strings }
  Finalize(Result);
  Move(FTokens[FHead], Result, SizeOf(TYAMLToken));
  FillChar(FTokens[FHead], SizeOf(TYAMLToken), 0);
  if Result.Kind = ytkStreamEnd then
  begin
    FDone := True;
    FLastToken := Result;
  end;
  Inc(FHead);
  Inc(FTokensParsed);
  if FHead = FTail then
  begin
    FHead := 0;
    FTail := 0;
  end;
end;

procedure TYAMLScanner.Skip;
begin
  if FDone then
    Exit;
  FetchMoreTokens;
  if FTokens[FHead].Kind = ytkStreamEnd then
  begin
    FDone := True;
    FLastToken := FTokens[FHead];
  end;
  with FTokens[FHead] do
  begin
    Value := '';
    Handle := '';
    Suffix := '';
  end;
  Inc(FHead);
  Inc(FTokensParsed);
  if FHead = FTail then
  begin
    FHead := 0;
    FTail := 0;
  end;
end;

{ Characters }

function TYAMLScanner.Ch(AOffset: Integer): Char;
begin
  if FPos + AOffset <= FLen then
    Result := FInput[FPos + AOffset]
  else
    Result := #0;
end;

function TYAMLScanner.Mark: TYAMLMark;
begin
  Result := YAMLMark(FLine + 1, FColumn + 1, FPos - 1);
end;

procedure TYAMLScanner.Advance;
var
  B: Byte;
begin
  B := Ord(FInput[FPos]);
  if B < $80 then
    Inc(FPos)
  else if B >= $F0 then
    Inc(FPos, 4)
  else if B >= $E0 then
    Inc(FPos, 3)
  else
    Inc(FPos, 2);
  Inc(FColumn);
end;

procedure TYAMLScanner.AdvanceBreak;
begin
  if (Ch(0) = #13) and (Ch(1) = #10) then
    Inc(FPos, 2)
  else
    Inc(FPos);
  Inc(FLine);
  FColumn := 0;
  FLineHasToken := False;
  FTabSeen := False;
  FTabInSeparation := False;
end;

procedure TYAMLScanner.CopyChar(var ABuffer: TYAMLTextBuffer);
var
  Start: SizeInt;
begin
  Start := FPos;
  Advance;
  ABuffer.AddBytes(FInput, Start, FPos - Start);
end;

procedure TYAMLScanner.ReadBreak(var ABuffer: TYAMLTextBuffer);
begin
  ABuffer.Add(#10);
  AdvanceBreak;
end;

function TYAMLScanner.AtDocumentIndicator: Boolean;
begin
  Result := (FColumn = 0)
    and (((Ch(0) = '-') and (Ch(1) = '-') and (Ch(2) = '-'))
      or ((Ch(0) = '.') and (Ch(1) = '.') and (Ch(2) = '.')))
    and IsBlankZ(Ch(3));
end;

function TYAMLScanner.IsPlainSafe(AChar: Char): Boolean;
begin
  Result := not IsBlankZ(AChar) and ((FFlowLevel = 0) or not IsFlowIndicator(AChar));
end;

{ Indentation of the current line for a token at its start: the spaces
  before the first tab when a tab occurs in the leading whitespace. }
function TYAMLScanner.LineIndent: Integer;
begin
  if FTabSeen then
    Result := FLeadingSpaces
  else
    Result := FColumn;
end;

procedure TYAMLScanner.Error(const AReason: string);
begin
  raise EYAMLParserException.Create(AReason, Mark, Snippet(Mark));
end;

procedure TYAMLScanner.ErrorAt(const AReason: string; const AMark: TYAMLMark);
begin
  raise EYAMLParserException.Create(AReason, AMark, Snippet(AMark));
end;

function TYAMLScanner.Snippet(const AMark: TYAMLMark): string;
begin
  Result := YAMLSnippet(FInput, AMark);
end;

{ Token queue }

{ Sets every field of AToken: a kind and position, no text }
procedure ResetToken(out AToken: TYAMLToken; AKind: TYAMLTokenKind; const AStart, AEnd: TYAMLMark);
begin
  AToken.Kind := AKind;
  AToken.StartMark := AStart;
  AToken.EndMark := AEnd;
  AToken.Value := '';
  AToken.Handle := '';
  AToken.Suffix := '';
  AToken.Style := Low(TYAMLScalarStyle);
  AToken.Major := 0;
  AToken.Minor := 0;
end;

{ Token queue. Slots at FTail and beyond never hold strings, so tokens are
  shifted with Move and fresh slots cleared with FillChar: no copying of
  managed fields on the hot path. }

{ Reserves the slot after the last token, cleared, and returns its index }
function TYAMLScanner.NewSlot: Integer;
var
  Count: Integer;
begin
  if FTail = Length(FTokens) then
  begin
    if FHead > 0 then
    begin
      { Slots before FHead were emptied by Skip: slide the live tokens down }
      Count := FTail - FHead;
      Move(FTokens[FHead], FTokens[0], Count * SizeOf(TYAMLToken));
      FillChar(FTokens[Count], (FTail - Count) * SizeOf(TYAMLToken), 0);
      FHead := 0;
      FTail := Count;
    end;
    if FTail = Length(FTokens) then
      SetLength(FTokens, Length(FTokens) * 2);
  end;
  Result := FTail;
  FillChar(FTokens[Result], SizeOf(TYAMLToken), 0);
  Inc(FTail);
end;

{ Bookkeeping for each queued token }
procedure TYAMLScanner.NoteToken(AKind: TYAMLTokenKind; AStyle: TYAMLScalarStyle);
begin
  FLastWasJSONNode := ((AKind = ytkScalar) and (AStyle in [yssSingleQuoted, yssDoubleQuoted]))
    or (AKind in [ytkFlowSequenceEnd, ytkFlowMappingEnd]);
  if not (AKind in [ytkStreamStart, ytkStreamEnd, ytkVersionDirective,
    ytkTagDirective, ytkReservedDirective, ytkDocumentEnd, ytkBlockEnd]) then
    FInDocument := True;
end;

procedure TYAMLScanner.Enqueue(const AToken: TYAMLToken);
var
  Slot: Integer;
begin
  Slot := NewSlot;  // may move FTokens: reserve before indexing
  FTokens[Slot] := AToken;
  NoteToken(AToken.Kind, AToken.Style);
end;

{ Queues a token that carries no text }
procedure TYAMLScanner.AddToken(AKind: TYAMLTokenKind; const AStart, AEnd: TYAMLMark);
var
  Slot: Integer;
begin
  Slot := NewSlot;  // may move FTokens: reserve before indexing
  with FTokens[Slot] do
  begin
    Kind := AKind;
    StartMark := AStart;
    EndMark := AEnd;
  end;
  NoteToken(AKind, yssAny);
end;

{ Inserts a token that carries no text AIndex places after the head }
procedure TYAMLScanner.InsertToken(AIndex: Integer; AKind: TYAMLTokenKind; const AMark: TYAMLMark);
var
  Position: Integer;
begin
  NewSlot;
  Position := FHead + AIndex;
  { Shift the raw bytes up one slot, then clear the vacated slot without
    releasing what moved out of it }
  if FTail - 1 > Position then
    Move(FTokens[Position], FTokens[Position + 1], (FTail - 1 - Position) * SizeOf(TYAMLToken));
  FillChar(FTokens[Position], SizeOf(TYAMLToken), 0);
  with FTokens[Position] do
  begin
    Kind := AKind;
    StartMark := AMark;
    EndMark := AMark;
  end;
end;

procedure TYAMLScanner.FetchMoreTokens;
var
  NeedMore: Boolean;
  I: Integer;
begin
  repeat
    NeedMore := FHead = FTail;
    if not NeedMore then
    begin
      StaleSimpleKeys;
      for I := 0 to FFlowLevel do
        if FSimpleKeys[I].Possible and (FSimpleKeys[I].TokenNumber = FTokensParsed) then
        begin
          NeedMore := True;
          Break;
        end;
    end;
    if not NeedMore or FStreamEndProduced then
      Exit;
    FetchNextToken;
  until False;
end;

procedure TYAMLScanner.FetchNextToken;
var
  C: Char;
begin
  if not FStreamStartProduced then
  begin
    FetchStreamStart;
    Exit;
  end;

  ScanToNextToken;
  StaleSimpleKeys;
  UnrollIndent(FColumn);

  FTokenAtLineStart := not FLineHasToken;
  FTokenTabIndented := FTokenAtLineStart and FTabSeen and (FFlowLevel = 0);
  FTokenAfterTab := FTabInSeparation and not FTokenAtLineStart and (FFlowLevel = 0);
  FLineHasToken := True;

  C := Ch(0);
  if C = #0 then
  begin
    FetchStreamEnd;
    Exit;
  end;

  if FTokenTabIndented and (FLeadingSpaces <= FIndent) then
    Error(TabIndentMessage);
  if (FFlowLevel > 0) and FTokenAtLineStart and (LineIndent <= FIndent) then
    Error('flow content must be indented more than the enclosing block');

  if (FColumn = 0) and (C = '%') and not FInDocument then
  begin
    FetchDirective;
    Exit;
  end;
  if AtDocumentIndicator then
  begin
    if C = '-' then
      FetchDocumentIndicator(ytkDocumentStart)
    else
      FetchDocumentIndicator(ytkDocumentEnd);
    Exit;
  end;

  case C of
    '[': begin FetchFlowCollectionStart(ytkFlowSequenceStart); Exit; end;
    '{': begin FetchFlowCollectionStart(ytkFlowMappingStart); Exit; end;
    ']': begin FetchFlowCollectionEnd(ytkFlowSequenceEnd); Exit; end;
    '}': begin FetchFlowCollectionEnd(ytkFlowMappingEnd); Exit; end;
    ',': begin FetchFlowEntry; Exit; end;
  end;

  if (C = '-') and IsBlankZ(Ch(1)) then
  begin
    FetchBlockEntry;
    Exit;
  end;
  if (C = '?') and (IsBlankZ(Ch(1)) or ((FFlowLevel > 0) and IsFlowIndicator(Ch(1)))) then
  begin
    FetchKey;
    Exit;
  end;
  if (C = ':') and (IsBlankZ(Ch(1))
    or ((FFlowLevel > 0) and (IsFlowIndicator(Ch(1)) or FLastWasJSONNode))) then
  begin
    FetchValue;
    Exit;
  end;

  case C of
    '*': begin FetchAnchor(ytkAlias); Exit; end;
    '&': begin FetchAnchor(ytkAnchor); Exit; end;
    '!': begin FetchTag; Exit; end;
    '''': begin FetchFlowScalar(True); Exit; end;
    '"': begin FetchFlowScalar(False); Exit; end;
  end;
  if FFlowLevel = 0 then
    case C of
      '|': begin FetchBlockScalar(True); Exit; end;
      '>': begin FetchBlockScalar(False); Exit; end;
    end;

  if not IsIndicator(C)
    or ((C in ['-', '?', ':']) and IsPlainSafe(Ch(1))) then
  begin
    FetchPlainScalar;
    Exit;
  end;

  case C of
    '#': Error('a comment must be separated from other tokens by whitespace');
    '@', '`': Error(Format('found reserved indicator ''%s'' that cannot start a plain scalar', [C]));
  else
    Error(Format('found character ''%s'' that cannot start any token', [C]));
  end;
end;

{ Indentation, flow levels and simple keys }

procedure TYAMLScanner.RollIndent(AColumn, ANumber: Integer; AKind: TYAMLTokenKind;
  const AMark: TYAMLMark);
begin
  if FFlowLevel > 0 then
    Exit;
  if FIndent < AColumn then
  begin
    if FIndentCount = Length(FIndents) then
      SetLength(FIndents, FIndentCount * 2 + 8);
    FIndents[FIndentCount] := FIndent;
    Inc(FIndentCount);
    FIndent := AColumn;
    if ANumber = -1 then
      AddToken(AKind, AMark, AMark)
    else
      InsertToken(ANumber - FTokensParsed, AKind, AMark);
  end;
end;

procedure TYAMLScanner.UnrollIndent(AColumn: Integer);
begin
  if FFlowLevel > 0 then
    Exit;
  while FIndent > AColumn do
  begin
    AddToken(ytkBlockEnd, Mark, Mark);
    Dec(FIndentCount);
    FIndent := FIndents[FIndentCount];
  end;
end;

procedure TYAMLScanner.IncreaseFlowLevel(AKind: Char);
begin
  Inc(FFlowLevel);
  if FFlowLevel >= Length(FSimpleKeys) then
    SetLength(FSimpleKeys, Length(FSimpleKeys) * 2);
  FSimpleKeys[FFlowLevel] := Default(TSimpleKey);
  FSimpleKeys[FFlowLevel].FlowKind := AKind;
end;

procedure TYAMLScanner.DecreaseFlowLevel;
begin
  if FFlowLevel > 0 then
  begin
    FSimpleKeys[FFlowLevel].Possible := False;
    Dec(FFlowLevel);
  end;
end;

procedure TYAMLScanner.SaveSimpleKey;
begin
  if not FSimpleKeyAllowed then
    Exit;
  RemoveSimpleKey;
  with FSimpleKeys[FFlowLevel] do
  begin
    Possible := True;
    Required := (FFlowLevel = 0) and (FIndent = FColumn);
    TabIndented := FTokenTabIndented;
    AfterTab := FTokenAfterTab;
    TokenNumber := FTokensParsed + (FTail - FHead);
    Line := FLine;
    Column := FColumn;
    Mark := Self.Mark;
  end;
end;

procedure TYAMLScanner.RemoveSimpleKey;
begin
  with FSimpleKeys[FFlowLevel] do
  begin
    if Possible and Required then
      ErrorAt('could not find expected '':''', Mark);
    Possible := False;
  end;
end;

procedure TYAMLScanner.StaleSimpleKeys;
var
  I: Integer;
  MultiLine: Boolean;
begin
  for I := 0 to FFlowLevel do
    if FSimpleKeys[I].Possible then
    begin
      { Implicit keys are single-line and at most 1024 characters, except
        in flow mappings, where a key may span lines. }
      MultiLine := (I > 0) and (FSimpleKeys[I].FlowKind = '{');
      if not MultiLine and ((FSimpleKeys[I].Line < FLine)
        or (FColumn - FSimpleKeys[I].Column > MaxSimpleKeyLength)) then
      begin
        if FSimpleKeys[I].Required then
          ErrorAt('could not find expected '':''', FSimpleKeys[I].Mark);
        FSimpleKeys[I].Possible := False;
      end;
    end;
end;

procedure TYAMLScanner.ScanToNextToken;
begin
  FTabInSeparation := False;
  repeat
    while (Ch(0) = ' ') or (Ch(0) = #9) do
    begin
      if Ch(0) = #9 then
        if FLineHasToken then
          FTabInSeparation := True
        else if not FTabSeen then
        begin
          FTabSeen := True;
          FLeadingSpaces := FColumn;
        end;
      Advance;
    end;
    if (Ch(0) = '#') and ((FPos = 1) or (FInput[FPos - 1] in [' ', #9, #10, #13])) then
      while not IsBreakZ(Ch(0)) do
        Advance;
    if IsBreak(Ch(0)) then
    begin
      AdvanceBreak;
      if FFlowLevel = 0 then
        FSimpleKeyAllowed := True;
    end
    else
      Break;
  until False;
end;

{ Fetchers }

procedure TYAMLScanner.FetchStreamStart;
begin
  FIndent := -1;
  FSimpleKeyAllowed := True;
  FStreamStartProduced := True;
  AddToken(ytkStreamStart, Mark, Mark);
end;

procedure TYAMLScanner.FetchStreamEnd;
var
  I: Integer;
begin
  UnrollIndent(-1);
  for I := 0 to FFlowLevel do
  begin
    if FSimpleKeys[I].Possible and FSimpleKeys[I].Required then
      ErrorAt('could not find expected '':''', FSimpleKeys[I].Mark);
    FSimpleKeys[I].Possible := False;
  end;
  FSimpleKeyAllowed := False;
  FStreamEndProduced := True;
  AddToken(ytkStreamEnd, Mark, Mark);
end;

procedure TYAMLScanner.FetchDirective;
begin
  UnrollIndent(-1);
  RemoveSimpleKey;
  FSimpleKeyAllowed := False;
  Enqueue(ScanDirective);
end;

procedure TYAMLScanner.FetchDocumentIndicator(AKind: TYAMLTokenKind);
var
  StartMark: TYAMLMark;
begin
  UnrollIndent(-1);
  RemoveSimpleKey;
  FSimpleKeyAllowed := False;
  StartMark := Mark;
  Advance;
  Advance;
  Advance;
  AddToken(AKind, StartMark, Mark);
  FInDocument := AKind = ytkDocumentStart;
end;

procedure TYAMLScanner.FetchFlowCollectionStart(AKind: TYAMLTokenKind);
var
  StartMark: TYAMLMark;
begin
  SaveSimpleKey;
  if AKind = ytkFlowSequenceStart then
    IncreaseFlowLevel('[')
  else
    IncreaseFlowLevel('{');
  FSimpleKeyAllowed := True;
  StartMark := Mark;
  Advance;
  AddToken(AKind, StartMark, Mark);
end;

procedure TYAMLScanner.FetchFlowCollectionEnd(AKind: TYAMLTokenKind);
var
  StartMark: TYAMLMark;
begin
  RemoveSimpleKey;
  DecreaseFlowLevel;
  FSimpleKeyAllowed := False;
  StartMark := Mark;
  Advance;
  AddToken(AKind, StartMark, Mark);
end;

procedure TYAMLScanner.FetchFlowEntry;
var
  StartMark: TYAMLMark;
begin
  RemoveSimpleKey;
  FSimpleKeyAllowed := True;
  StartMark := Mark;
  Advance;
  AddToken(ytkFlowEntry, StartMark, Mark);
end;

procedure TYAMLScanner.FetchBlockEntry;
var
  StartMark: TYAMLMark;
begin
  if FFlowLevel = 0 then
  begin
    if not FSimpleKeyAllowed then
      Error('block sequence entries are not allowed in this context');
    if FTokenTabIndented then
      Error(TabIndentMessage);
    if FTokenAfterTab then
      Error(TabSeparationMessage);
    RollIndent(FColumn, -1, ytkBlockSequenceStart, Mark);
  end;
  RemoveSimpleKey;
  FSimpleKeyAllowed := True;
  StartMark := Mark;
  Advance;
  AddToken(ytkBlockEntry, StartMark, Mark);
end;

procedure TYAMLScanner.FetchKey;
var
  StartMark: TYAMLMark;
begin
  if FFlowLevel = 0 then
  begin
    if not FSimpleKeyAllowed then
      Error('mapping keys are not allowed in this context');
    if FTokenTabIndented then
      Error(TabIndentMessage);
    if FTokenAfterTab then
      Error(TabSeparationMessage);
    RollIndent(FColumn, -1, ytkBlockMappingStart, Mark);
  end;
  RemoveSimpleKey;
  FSimpleKeyAllowed := FFlowLevel = 0;
  StartMark := Mark;
  Advance;
  AddToken(ytkKey, StartMark, Mark);
end;

procedure TYAMLScanner.FetchValue;
var
  StartMark: TYAMLMark;
  Key: TSimpleKey;
begin
  Key := FSimpleKeys[FFlowLevel];
  if Key.Possible then
  begin
    if Key.TabIndented then
      ErrorAt(TabIndentMessage, Key.Mark);
    if Key.AfterTab and (FFlowLevel = 0) then
      ErrorAt(TabSeparationMessage, Key.Mark);
    InsertToken(Key.TokenNumber - FTokensParsed, ytkKey, Key.Mark);
    RollIndent(Key.Column, Key.TokenNumber, ytkBlockMappingStart, Key.Mark);
    FSimpleKeys[FFlowLevel].Possible := False;
    FSimpleKeyAllowed := False;
  end
  else
  begin
    if FFlowLevel = 0 then
    begin
      if not FSimpleKeyAllowed then
        Error('mapping values are not allowed in this context');
      if FTokenTabIndented then
        Error(TabIndentMessage);
      RollIndent(FColumn, -1, ytkBlockMappingStart, Mark);
    end;
    FSimpleKeyAllowed := FFlowLevel = 0;
  end;
  StartMark := Mark;
  Advance;
  AddToken(ytkValue, StartMark, Mark);
end;

procedure TYAMLScanner.FetchAnchor(AKind: TYAMLTokenKind);
begin
  SaveSimpleKey;
  FSimpleKeyAllowed := False;
  Enqueue(ScanAnchor(AKind));
end;

procedure TYAMLScanner.FetchTag;
begin
  SaveSimpleKey;
  FSimpleKeyAllowed := False;
  Enqueue(ScanTag);
end;

procedure TYAMLScanner.FetchBlockScalar(ALiteral: Boolean);
begin
  RemoveSimpleKey;
  FSimpleKeyAllowed := True;
  Enqueue(ScanBlockScalar(ALiteral));
end;

procedure TYAMLScanner.FetchFlowScalar(ASingle: Boolean);
begin
  SaveSimpleKey;
  FSimpleKeyAllowed := False;
  Enqueue(ScanFlowScalar(ASingle));
end;

procedure TYAMLScanner.FetchPlainScalar;
begin
  SaveSimpleKey;
  FSimpleKeyAllowed := False;
  Enqueue(ScanPlainScalar);
end;

{ Directives }

function TYAMLScanner.ScanDirective: TYAMLToken;
var
  StartMark: TYAMLMark;
  Name, Params: TYAMLTextBuffer;

  procedure RequireBlanks;
  begin
    if not IsBlank(Ch(0)) then
      Error('expected whitespace in directive');
    while IsBlank(Ch(0)) do
      Advance;
  end;

begin
  Name.Clear;
  Params.Clear;
  StartMark := Mark;
  Advance;  // '%'
  while not IsBlankZ(Ch(0)) do
    CopyChar(Name);
  if Name.IsEmpty then
    Error('expected a directive name');

  ResetToken(Result, ytkReservedDirective, StartMark, StartMark);
  if Name.Text = 'YAML' then
  begin
    Result.Kind := ytkVersionDirective;
    RequireBlanks;
    Result.Major := ScanVersionNumber;
    if Ch(0) <> '.' then
      Error('expected ''.'' in the %YAML version');
    Advance;
    Result.Minor := ScanVersionNumber;
  end
  else if Name.Text = 'TAG' then
  begin
    Result.Kind := ytkTagDirective;
    RequireBlanks;
    Result.Handle := ScanTagHandle(True);
    RequireBlanks;
    Result.Suffix := ScanTagURI(ukPrefix, '');
    if Result.Suffix = '' then
      Error('expected a tag prefix');
  end
  else
  begin
    Result.Value := Name.Text;
    while IsBlank(Ch(0)) do
      Advance;
    while not IsBreakZ(Ch(0)) and not ((Ch(0) = '#') and IsBlank(FInput[FPos - 1])) do
      CopyChar(Params);
    Result.Suffix := TrimRight(Params.Text);
  end;
  Result.EndMark := Mark;

  while IsBlank(Ch(0)) do
    Advance;
  if (Ch(0) = '#') and IsBlank(FInput[FPos - 1]) then
    while not IsBreakZ(Ch(0)) do
      Advance;
  if not IsBreakZ(Ch(0)) then
    Error('did not find expected comment or line break after directive');
end;

function TYAMLScanner.ScanVersionNumber: Integer;
var
  Digits: Integer;
begin
  Result := 0;
  Digits := 0;
  while Ch(0) in ['0'..'9'] do
  begin
    Inc(Digits);
    if Digits > 9 then
      Error('%YAML version number is too long');
    Result := Result * 10 + Ord(Ch(0)) - Ord('0');
    Advance;
  end;
  if Digits = 0 then
    Error('expected a %YAML version number');
end;

{ Tags and anchors }

function TYAMLScanner.ScanTagHandle(ADirective: Boolean): string;
var
  Buffer: TYAMLTextBuffer;
begin
  Buffer.Clear;
  if Ch(0) <> '!' then
    Error('expected ''!'' to start a tag handle');
  Buffer.Add('!');
  Advance;
  while IsWordChar(Ch(0)) do
    CopyChar(Buffer);
  if Ch(0) = '!' then
  begin
    Buffer.Add('!');
    Advance;
  end
  else if ADirective and (Buffer.Length > 1) then
    Error('expected ''!'' to end a tag handle');
  Result := Buffer.Text;
end;

function TYAMLScanner.ScanTagURI(AKind: TURIKind; const AHead: string): string;
var
  Buffer: TYAMLTextBuffer;
  High, Low: Integer;
begin
  Buffer.Clear;
  Buffer.Add(AHead);
  repeat
    if Ch(0) = '%' then
    begin
      High := HexValue(Ch(1));
      Low := HexValue(Ch(2));
      if (High < 0) or (Low < 0) then
        Error('expected two hexadecimal digits after ''%'' in a tag');
      Buffer.Add(Chr(High * 16 + Low));
      Advance;
      Advance;
      Advance;
    end
    else if ((AKind = ukShorthand) and IsTagChar(Ch(0)))
      or ((AKind <> ukShorthand) and IsURIChar(Ch(0))) then
      CopyChar(Buffer)
    else
      Break;
  until False;
  Result := Buffer.Text;
end;

function TYAMLScanner.ScanTag: TYAMLToken;
var
  StartMark: TYAMLMark;
  Handle, Suffix: string;
begin
  StartMark := Mark;
  if Ch(1) = '<' then
  begin
    Advance;
    Advance;
    Handle := '';
    Suffix := ScanTagURI(ukVerbatim, '');
    if Ch(0) <> '>' then
      Error('expected ''>'' to end a verbatim tag');
    Advance;
    if Suffix = '' then
      Error('a verbatim tag must not be empty');
  end
  else
  begin
    Handle := ScanTagHandle(False);
    if (Length(Handle) > 1) and (Handle[Length(Handle)] = '!') then
    begin
      Suffix := ScanTagURI(ukShorthand, '');
      if Suffix = '' then
        Error('expected a tag suffix after ' + Handle);
    end
    else
    begin
      Suffix := ScanTagURI(ukShorthand, Copy(Handle, 2, MaxInt));
      Handle := '!';
      if Suffix = '' then
      begin
        Handle := '';
        Suffix := '!';
      end;
    end;
  end;
  if not (IsBlankZ(Ch(0)) or ((FFlowLevel > 0) and (Ch(0) in [',', ']', '}']))) then
    Error('expected whitespace after a tag');
  ResetToken(Result, ytkTag, StartMark, Mark);
  Result.Handle := Handle;
  Result.Suffix := Suffix;
end;

function TYAMLScanner.ScanAnchor(AKind: TYAMLTokenKind): TYAMLToken;
var
  StartMark: TYAMLMark;
  Buffer: TYAMLTextBuffer;
begin
  Buffer.Clear;
  StartMark := Mark;
  Advance;  // '&' or '*'
  while not IsBlankZ(Ch(0)) and not IsFlowIndicator(Ch(0)) do
    CopyChar(Buffer);
  if Buffer.IsEmpty then
    if AKind = ytkAnchor then
      Error('expected an anchor name after ''&''')
    else
      Error('expected an alias name after ''*''');
  ResetToken(Result, AKind, StartMark, Mark);
  Result.Value := Buffer.Text;
end;

{ Block scalars }

function TYAMLScanner.ScanBlockScalar(ALiteral: Boolean): TYAMLToken;
var
  StartMark: TYAMLMark;
  Chomping, Increment, Indent, MinIndent: Integer;
  LeadingBlank, TrailingBlank: Boolean;

  procedure ReadIndicator;
  begin
    if Ch(0) = '0' then
      Error('a block scalar indentation indicator must be between 1 and 9');
    Increment := Ord(Ch(0)) - Ord('0');
    Advance;
  end;

  procedure ReadChomping;
  begin
    if Ch(0) = '+' then
      Chomping := 1
    else
      Chomping := -1;
    Advance;
  end;

begin
  FBuffer.Clear;
  FLeading.Clear;
  FTrailing.Clear;
  StartMark := Mark;
  Advance;  // '|' or '>'

  Chomping := 0;
  Increment := 0;
  if Ch(0) in ['+', '-'] then
  begin
    ReadChomping;
    if Ch(0) in ['0'..'9'] then
      ReadIndicator;
  end
  else if Ch(0) in ['0'..'9'] then
  begin
    ReadIndicator;
    if Ch(0) in ['+', '-'] then
      ReadChomping;
  end;

  while IsBlank(Ch(0)) do
    Advance;
  if Ch(0) = '#' then
  begin
    if not IsBlank(FInput[FPos - 1]) then
      Error('a comment must be separated from the block scalar header by whitespace');
    while not IsBreakZ(Ch(0)) do
      Advance;
  end;
  if not IsBreakZ(Ch(0)) then
    Error('did not find expected comment or line break after the block scalar header');
  if IsBreak(Ch(0)) then
    AdvanceBreak;

  MinIndent := FIndent + 1;
  if Increment > 0 then
    Indent := FIndent + Increment
  else
    Indent := MinIndent;
  ScanBlockScalarBreaks(Indent, Increment = 0, MinIndent, FTrailing);

  LeadingBlank := False;
  while (FColumn = Indent) and (Ch(0) <> #0) and not AtDocumentIndicator do
  begin
    TrailingBlank := IsBlank(Ch(0));
    { Folding: a single line break between two non-indented lines
      becomes a space. }
    if not ALiteral and not FLeading.IsEmpty and not LeadingBlank and not TrailingBlank then
    begin
      if FTrailing.IsEmpty then
        FBuffer.Add(' ');
    end
    else
      FBuffer.Add(FLeading.Text);
    FLeading.Clear;
    FBuffer.Add(FTrailing.Text);
    FTrailing.Clear;

    LeadingBlank := IsBlank(Ch(0));
    while not IsBreakZ(Ch(0)) do
      CopyChar(FBuffer);
    if Ch(0) = #0 then
    begin
      { The last line ends at the end of the input: treat it as ending with a break }
      FLeading.Add(#10);
      Break;
    end;
    ReadBreak(FLeading);
    ScanBlockScalarBreaks(Indent, False, MinIndent, FTrailing);
  end;

  if Chomping <> -1 then
    FBuffer.Add(FLeading.Text);
  if Chomping = 1 then
    FBuffer.Add(FTrailing.Text);

  ResetToken(Result, ytkScalar, StartMark, Mark);
  Result.Value := FBuffer.Text;
  if ALiteral then
    Result.Style := yssLiteral
  else
    Result.Style := yssFolded;
end;

procedure TYAMLScanner.ScanBlockScalarBreaks(var AIndent: Integer; AAuto: Boolean;
  AMinIndent: Integer; var ABreaks: TYAMLTextBuffer);
var
  EmptyMax: Integer;
begin
  EmptyMax := 0;
  repeat
    while (AAuto or (FColumn < AIndent)) and (Ch(0) = ' ') do
      Advance;
    if (Ch(0) = #9) and ((AAuto and (FColumn < AMinIndent)) or (not AAuto and (FColumn < AIndent))) then
      Error('found a tab character where an indentation space is expected');
    if (Ch(0) = #0) and (FColumn > 0) and not FLineHasToken then
    begin
      { A last line of spaces without a line break counts as an empty line }
      if FColumn > EmptyMax then
        EmptyMax := FColumn;
      ABreaks.Add(#10);
      Break;
    end;
    if not IsBreak(Ch(0)) then
      Break;
    if FColumn > EmptyMax then
      EmptyMax := FColumn;
    ReadBreak(ABreaks);
  until False;

  if AAuto then
  begin
    if (Ch(0) <> #0) and (FColumn >= AMinIndent) and not AtDocumentIndicator then
    begin
      if EmptyMax > FColumn then
        Error('leading empty lines of a block scalar must not have more spaces than its first line');
      AIndent := FColumn;
    end
    else
    begin
      AIndent := AMinIndent;
      if EmptyMax > AIndent then
        AIndent := EmptyMax;
    end;
  end;
end;

{ Flow scalars }

function TYAMLScanner.ScanFlowScalar(ASingle: Boolean): TYAMLToken;
var
  StartMark: TYAMLMark;
  LeadingBlanks, AfterBreak, CountingSpaces: Boolean;
  LineSpaces: Integer;
  Quote: Char;
begin
  FBuffer.Clear;
  FLeading.Clear;
  FTrailing.Clear;
  FSpaces.Clear;
  StartMark := Mark;
  if ASingle then
    Quote := ''''
  else
    Quote := '"';
  Advance;  // opening quote
  AfterBreak := False;
  CountingSpaces := False;
  LineSpaces := 0;

  repeat
    if AtDocumentIndicator then
      Error('found a document indicator inside a quoted scalar');
    if Ch(0) = #0 then
      Error(Format('quoted scalar starting at line %d, column %d is not closed',
        [StartMark.Line, StartMark.Column]));
    if AfterBreak then
    begin
      { Continuation lines are indented with spaces; tabs may follow }
      if LineSpaces <= FIndent then
        Error('continuation lines of a quoted scalar must be indented more than the enclosing block');
      AfterBreak := False;
    end;

    LeadingBlanks := False;
    while not IsBlankZ(Ch(0)) do
    begin
      if ASingle and (Ch(0) = '''') and (Ch(1) = '''') then
      begin
        FBuffer.Add('''');
        Advance;
        Advance;
      end
      else if Ch(0) = Quote then
        Break
      else if not ASingle and (Ch(0) = '\') and IsBreak(Ch(1)) then
      begin
        { Escaped line break: join the lines without a space }
        Advance;
        AdvanceBreak;
        LeadingBlanks := True;
        AfterBreak := True;
        CountingSpaces := True;
        LineSpaces := 0;
        Break;
      end
      else if not ASingle and (Ch(0) = '\') then
        ScanEscape(FBuffer)
      else
        CopyChar(FBuffer);
    end;
    if Ch(0) = Quote then
      Break;

    while IsBlank(Ch(0)) or IsBreak(Ch(0)) do
      if IsBlank(Ch(0)) then
      begin
        if CountingSpaces then
          if Ch(0) = ' ' then
            Inc(LineSpaces)
          else
            CountingSpaces := False;
        if not LeadingBlanks then
          FSpaces.Add(Ch(0));
        Advance;
      end
      else
      begin
        if not LeadingBlanks then
        begin
          FSpaces.Clear;
          FLeading.Clear;
          ReadBreak(FLeading);
          LeadingBlanks := True;
        end
        else
          ReadBreak(FTrailing);
        AfterBreak := True;
        CountingSpaces := True;
        LineSpaces := 0;
      end;

    { Line folding: one break becomes a space, more breaks become n-1 newlines }
    if LeadingBlanks then
    begin
      if not FLeading.IsEmpty and FTrailing.IsEmpty then
        FBuffer.Add(' ')
      else
        FBuffer.Add(FTrailing.Text);
      FLeading.Clear;
      FTrailing.Clear;
    end
    else
    begin
      FBuffer.Add(FSpaces.Text);
      FSpaces.Clear;
    end;
  until False;
  Advance;  // closing quote

  if not (IsBlankZ(Ch(0)) or (Ch(0) = ':')
    or ((FFlowLevel > 0) and (Ch(0) in [',', ']', '}']))) then
    Error('expected whitespace, a comment or a line break after a quoted scalar');

  ResetToken(Result, ytkScalar, StartMark, Mark);
  Result.Value := FBuffer.Text;
  if ASingle then
    Result.Style := yssSingleQuoted
  else
    Result.Style := yssDoubleQuoted;
end;

procedure TYAMLScanner.ScanEscape(var ABuffer: TYAMLTextBuffer);
var
  EscapeMark: TYAMLMark;
  Digits, I, Value: Integer;
  CodePoint: Cardinal;
begin
  EscapeMark := Mark;
  Advance;  // '\'
  Digits := 0;
  case Ch(0) of
    '0': ABuffer.Add(#0);
    'a': ABuffer.Add(#7);
    'b': ABuffer.Add(#8);
    't', #9: ABuffer.Add(#9);
    'n': ABuffer.Add(#10);
    'v': ABuffer.Add(#11);
    'f': ABuffer.Add(#12);
    'r': ABuffer.Add(#13);
    'e': ABuffer.Add(#27);
    ' ': ABuffer.Add(' ');
    '"': ABuffer.Add('"');
    '/': ABuffer.Add('/');
    '\': ABuffer.Add('\');
    'N': ABuffer.AddCodePoint($85);
    '_': ABuffer.AddCodePoint($A0);
    'L': ABuffer.AddCodePoint($2028);
    'P': ABuffer.AddCodePoint($2029);
    'x': Digits := 2;
    'u': Digits := 4;
    'U': Digits := 8;
  else
    ErrorAt(Format('found unknown escape sequence ''\%s''', [Ch(0)]), EscapeMark);
  end;
  Advance;

  if Digits > 0 then
  begin
    CodePoint := 0;
    for I := 1 to Digits do
    begin
      Value := HexValue(Ch(0));
      if Value < 0 then
        ErrorAt(Format('expected %d hexadecimal digits in escape sequence', [Digits]), EscapeMark);
      CodePoint := CodePoint * 16 + Cardinal(Value);
      Advance;
    end;
    if (CodePoint > $10FFFF) or ((CodePoint >= $D800) and (CodePoint <= $DFFF)) then
      ErrorAt('escape sequence is not a valid Unicode character', EscapeMark);
    ABuffer.AddCodePoint(CodePoint);
  end;
end;

{ Plain scalars }

function TYAMLScanner.ScanPlainScalar: TYAMLToken;
var
  StartMark, EndMark: TYAMLMark;
  LeadingBlanks, CountingSpaces: Boolean;
  Indent, LineSpaces, Effective: Integer;
  RunStart: SizeInt;
  C: Char;
begin
  FBuffer.Clear;
  FTrailing.Clear;
  FSpaces.Clear;
  StartMark := Mark;
  EndMark := StartMark;
  Indent := FIndent + 1;
  LeadingBlanks := False;
  CountingSpaces := False;
  LineSpaces := 0;

  repeat
    if AtDocumentIndicator then
      Break;
    if Ch(0) = '#' then
      Break;

    while not IsBlankZ(Ch(0)) do
    begin
      if (Ch(0) = ':') and (IsBlankZ(Ch(1))
        or ((FFlowLevel > 0) and IsFlowIndicator(Ch(1)))) then
        Break;
      if (FFlowLevel > 0) and IsFlowIndicator(Ch(0)) then
        Break;

      if LeadingBlanks then
      begin
        if FTrailing.IsEmpty then
          FBuffer.Add(' ')
        else
          FBuffer.Add(FTrailing.Text);
        FTrailing.Clear;
        LeadingBlanks := False;
      end
      else if not FSpaces.IsEmpty then
      begin
        FBuffer.Add(FSpaces.Text);
        FSpaces.Clear;
      end;

      { Copy the run of characters up to the next blank or indicator at once }
      RunStart := FPos;
      repeat
        Advance;
        C := Ch(0);
      until IsBlankZ(C) or ((C = ':') and (IsBlankZ(Ch(1)) or ((FFlowLevel > 0) and IsFlowIndicator(Ch(1)))))
        or ((FFlowLevel > 0) and IsFlowIndicator(C));
      FBuffer.AddBytes(FInput, RunStart, FPos - RunStart);
      EndMark := Mark;
    end;

    if not (IsBlank(Ch(0)) or IsBreak(Ch(0))) then
      Break;

    while IsBlank(Ch(0)) or IsBreak(Ch(0)) do
      if IsBlank(Ch(0)) then
      begin
        if CountingSpaces then
          if Ch(0) = ' ' then
            Inc(LineSpaces)
          else
          begin
            { A tab in the leading whitespace: indentation is the spaces before it }
            CountingSpaces := False;
            FTabSeen := True;
            FLeadingSpaces := LineSpaces;
          end;
        if not LeadingBlanks then
          FSpaces.Add(Ch(0));
        Advance;
      end
      else
      begin
        if not LeadingBlanks then
        begin
          FSpaces.Clear;
          LeadingBlanks := True;
          AdvanceBreak;
        end
        else
          ReadBreak(FTrailing);
        CountingSpaces := True;
        LineSpaces := 0;
      end;

    if LeadingBlanks then
      Effective := LineIndent
    else
      Effective := FColumn;
    if Effective < Indent then
      Break;
  until False;

  if LeadingBlanks then
    FSimpleKeyAllowed := True;

  ResetToken(Result, ytkScalar, StartMark, EndMark);
  Result.Value := FBuffer.Text;
  Result.Style := yssPlain;
end;

end.
