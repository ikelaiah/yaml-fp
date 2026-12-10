{ YAML.pas
  The one unit most programs need: `uses YAML;`

  Status: v1.1.0 in development. See docs/Roadmap.md.
  For the streaming event API, add `uses YAML.Parser, YAML.Emitter`.

  Follows the YAML 1.2.2 specification. Unit layout:
    YAML.Types       positions, styles, exceptions, options, node tree
    YAML.Reader      bytes -> validated UTF-8 (BOM, UTF-16/32 detection)
    YAML.Scanner     text -> tokens
    YAML.Parser      tokens -> events (streaming API)
    YAML.Composer    events -> documents
    YAML.Resolver    scalar text -> null, boolean, integer, float or string
    YAML.Serializer  documents -> events
    YAML.Emitter     events -> text
    YAML.JSON        node tree <-> JSON through fcl-json (separate `uses`)
}
unit YAML;

{$mode objfpc}{$H+}{$J-}

interface

uses
  Classes, YAML.Types;

const
  { yaml-fp release, kept in step with packages/lazarus/yaml_fp.lpk }
  YAMLFPVersion = '1.1.0';
  { The YAML specification version yaml-fp follows }
  YAMLSpecVersion = '1.2.2';

type
  { Re-exported types }
  TYAMLMark = YAML.Types.TYAMLMark;
  TYAMLScalarStyle = YAML.Types.TYAMLScalarStyle;
  TYAMLSchema = YAML.Types.TYAMLSchema;
  TYAMLNodeKind = YAML.Types.TYAMLNodeKind;
  TYAMLScalarKind = YAML.Types.TYAMLScalarKind;
  TYAMLParseOptions = YAML.Types.TYAMLParseOptions;
  TYAMLEmitOptions = YAML.Types.TYAMLEmitOptions;
  TYAMLTagDirective = YAML.Types.TYAMLTagDirective;
  TYAMLTagDirectives = YAML.Types.TYAMLTagDirectives;
  TYAMLNode = YAML.Types.TYAMLNode;
  TYAMLScalar = YAML.Types.TYAMLScalar;
  TYAMLSequence = YAML.Types.TYAMLSequence;
  TYAMLMapping = YAML.Types.TYAMLMapping;
  TYAMLAlias = YAML.Types.TYAMLAlias;
  TYAMLPair = YAML.Types.TYAMLPair;
  TYAMLDocument = YAML.Types.TYAMLDocument;
  TYAMLStream = YAML.Types.TYAMLStream;

  { Re-exported exceptions }
  EYAMLException = YAML.Types.EYAMLException;
  EYAMLParserException = YAML.Types.EYAMLParserException;
  EYAMLEmitterException = YAML.Types.EYAMLEmitterException;

const
  { Re-exported enumeration values }
  yssPlain = YAML.Types.yssPlain;
  yssSingleQuoted = YAML.Types.yssSingleQuoted;
  yssDoubleQuoted = YAML.Types.yssDoubleQuoted;
  yssLiteral = YAML.Types.yssLiteral;
  yssFolded = YAML.Types.yssFolded;
  yssAny = YAML.Types.yssAny;
  ysCore = YAML.Types.ysCore;
  ysJSON = YAML.Types.ysJSON;
  ysFailsafe = YAML.Types.ysFailsafe;
  ynkScalar = YAML.Types.ynkScalar;
  ynkSequence = YAML.Types.ynkSequence;
  ynkMapping = YAML.Types.ynkMapping;
  ynkAlias = YAML.Types.ynkAlias;
  yskNull = YAML.Types.yskNull;
  yskBoolean = YAML.Types.yskBoolean;
  yskInteger = YAML.Types.yskInteger;
  yskFloat = YAML.Types.yskFloat;
  yskString = YAML.Types.yskString;

  { Re-exported tag constants }
  YAMLTagPrefix = YAML.Types.YAMLTagPrefix;
  YAMLTagNull = YAML.Types.YAMLTagNull;
  YAMLTagBool = YAML.Types.YAMLTagBool;
  YAMLTagInt = YAML.Types.YAMLTagInt;
  YAMLTagFloat = YAML.Types.YAMLTagFloat;
  YAMLTagStr = YAML.Types.YAMLTagStr;
  YAMLTagSeq = YAML.Types.YAMLTagSeq;
  YAMLTagMap = YAML.Types.YAMLTagMap;

{ The default parse options: Core schema, MaxDepth 512, no duplicate keys, merge keys on
  @returns The options record }
function DefaultYAMLParseOptions: TYAMLParseOptions;

{ Builders. Each returns a new node that the caller owns until it is added
  to a collection or set as a document root. }

{ @returns A string scalar; written plain when safe, quoted when needed }
function YAMLString(const AValue: string): TYAMLScalar;
{ @returns An integer scalar }
function YAMLInteger(AValue: Int64): TYAMLScalar;
{ @returns A float scalar with the shortest text that reads back exactly: 1.5, 1e-07, .inf }
function YAMLFloat(AValue: Double): TYAMLScalar;
{ @returns A boolean scalar: true or false }
function YAMLBoolean(AValue: Boolean): TYAMLScalar;
{ @returns A null scalar, written as null }
function YAMLNull: TYAMLScalar;
{ @param AValue A time in UTC
  @returns A timestamp scalar: 2001-12-14T21:59:43Z, or the date alone at midnight }
function YAMLDateTime(AValue: TDateTime): TYAMLScalar;
{ Builds a sequence from Pascal values and nodes
  @param AItems Strings, integers, floats, booleans, nil (null) and nodes: [80, 'web', YAMLNull]
  @returns The sequence; it owns the nodes passed in
  @raises EYAMLException on a value of another type; the nodes passed in are freed }
function YAMLSequence(const AItems: array of const): TYAMLSequence;
{ Builds a mapping from keys and values in turn
  @param APairs Key, value, key, value...: ['host', 'localhost', 'port', 8080]
  @returns The mapping; it owns the nodes passed in
  @raises EYAMLException on an odd count, a repeated key or a value of another type;
    the nodes passed in are freed }
function YAMLMapping(const APairs: array of const): TYAMLMapping;

{ Parses a single-document YAML text. An empty text gives a document whose root is null
  @param AText The YAML text; UTF-8, UTF-16 or UTF-32, with or without a byte order mark
  @returns The document; the caller frees it, which frees the whole tree
  @raises EYAMLParserException on invalid YAML or more than one document }
function ParseYAML(const AText: RawByteString): TYAMLDocument; overload;
{ Parses a single-document YAML text with options
  @param AText The YAML text
  @param AOptions Schema and limits
  @returns The document; the caller frees it
  @raises EYAMLParserException on invalid YAML or more than one document }
function ParseYAML(const AText: RawByteString; const AOptions: TYAMLParseOptions): TYAMLDocument; overload;

{ Parses a single-document YAML file
  @param AFileName The file
  @returns The document; the caller frees it
  @raises EFOpenError if the file cannot be opened
  @raises EYAMLParserException on invalid YAML or more than one document }
function ParseYAMLFromFile(const AFileName: string): TYAMLDocument; overload;
function ParseYAMLFromFile(const AFileName: string; const AOptions: TYAMLParseOptions): TYAMLDocument; overload;

{ Parses a single YAML document from the rest of a stream
  @param AStream The source; read from its current position to the end
  @returns The document; the caller frees it
  @raises EYAMLParserException on invalid YAML or more than one document }
function ParseYAMLFromStream(AStream: TStream): TYAMLDocument; overload;
function ParseYAMLFromStream(AStream: TStream; const AOptions: TYAMLParseOptions): TYAMLDocument; overload;

{ Parses every document of a YAML text ('---' separated)
  @param AText The YAML text
  @returns The documents (none for an empty text); the caller frees the stream
  @raises EYAMLParserException on invalid YAML }
function ParseYAMLAll(const AText: RawByteString): TYAMLStream; overload;
function ParseYAMLAll(const AText: RawByteString; const AOptions: TYAMLParseOptions): TYAMLStream; overload;

{ Parses every document of a YAML file
  @raises EFOpenError if the file cannot be opened
  @raises EYAMLParserException on invalid YAML }
function ParseYAMLAllFromFile(const AFileName: string): TYAMLStream; overload;
function ParseYAMLAllFromFile(const AFileName: string; const AOptions: TYAMLParseOptions): TYAMLStream; overload;

{ Parses every document from the rest of a stream
  @raises EYAMLParserException on invalid YAML }
function ParseYAMLAllFromStream(AStream: TStream): TYAMLStream; overload;
function ParseYAMLAllFromStream(AStream: TStream; const AOptions: TYAMLParseOptions): TYAMLStream; overload;

{ The default emit options: indent 2, line width 80, indented sequences, styles preserved, Core schema
  @returns The options record }
function DefaultYAMLEmitOptions: TYAMLEmitOptions;

{ Writes a document as YAML text
  @param ADocument The document
  @returns UTF-8 YAML text, ending with a line break
  @raises EYAMLEmitterException if the tree cannot be written as YAML (invalid UTF-8,
    an alias to a node not written before it, an invalid anchor name) }
function SerializeYAML(ADocument: TYAMLDocument): string; overload;
function SerializeYAML(ADocument: TYAMLDocument; const AOptions: TYAMLEmitOptions): string; overload;

{ Writes a node as a one-document YAML text
  @param ANode The node; the caller keeps ownership }
function SerializeYAML(ANode: TYAMLNode): string; overload;
function SerializeYAML(ANode: TYAMLNode; const AOptions: TYAMLEmitOptions): string; overload;

{ Writes every document of a stream, separated by '---' }
function SerializeYAML(AStream: TYAMLStream): string; overload;
function SerializeYAML(AStream: TYAMLStream; const AOptions: TYAMLEmitOptions): string; overload;

{ Writes a document to a file as UTF-8, replacing the file
  @returns False if the file cannot be written
  @raises EYAMLEmitterException if the tree cannot be written as YAML }
function SerializeYAMLToFile(ADocument: TYAMLDocument; const AFileName: string): Boolean; overload;
function SerializeYAMLToFile(ADocument: TYAMLDocument; const AFileName: string;
  const AOptions: TYAMLEmitOptions): Boolean; overload;
function SerializeYAMLToFile(AStream: TYAMLStream; const AFileName: string): Boolean; overload;
function SerializeYAMLToFile(AStream: TYAMLStream; const AFileName: string;
  const AOptions: TYAMLEmitOptions): Boolean; overload;

{ Writes a document to a stream as UTF-8, from the stream's current position
  @raises EYAMLEmitterException if the tree cannot be written as YAML }
procedure SerializeYAMLToStream(ADocument: TYAMLDocument; AStream: TStream); overload;
procedure SerializeYAMLToStream(ADocument: TYAMLDocument; AStream: TStream;
  const AOptions: TYAMLEmitOptions); overload;

{ Writes each document as UTF-8 without accumulating the full output.
  @param ADocuments The documents, which remain owned by the caller
  @param ADestination The caller-owned stream, written from its current position
  @raises EYAMLEmitterException if a document cannot be written as YAML
  @note On failure, completed documents remain written. An I/O failure can
    leave partial bytes from the current document. }
procedure SerializeYAMLAllToStream(ADocuments: TYAMLStream; ADestination: TStream); overload;
procedure SerializeYAMLAllToStream(ADocuments: TYAMLStream; ADestination: TStream;
  const AOptions: TYAMLEmitOptions); overload;

implementation

uses
  SysUtils, YAML.Composer, YAML.Serializer;

{ Reads the rest of a stream; the size limit is checked before reading }
function ReadAll(AStream: TStream; const AOptions: TYAMLParseOptions): RawByteString;
var
  Size: Int64;
begin
  Result := '';
  Size := AStream.Size - AStream.Position;
  CheckYAMLInputSize(Size, AOptions);
  if Size <= 0 then
    Exit;
  SetLength(Result, Size);
  AStream.ReadBuffer(Result[1], Size);
end;

function ReadFile(const AFileName: string; const AOptions: TYAMLParseOptions): RawByteString;
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    Result := ReadAll(Stream, AOptions);
  finally
    Stream.Free;
  end;
end;

function DefaultYAMLParseOptions: TYAMLParseOptions;
begin
  Result := YAML.Types.DefaultYAMLParseOptions;
end;

function YAMLString(const AValue: string): TYAMLScalar;
begin
  Result := YAML.Types.YAMLString(AValue);
end;

function YAMLInteger(AValue: Int64): TYAMLScalar;
begin
  Result := YAML.Types.YAMLInteger(AValue);
end;

function YAMLFloat(AValue: Double): TYAMLScalar;
begin
  Result := YAML.Types.YAMLFloat(AValue);
end;

function YAMLBoolean(AValue: Boolean): TYAMLScalar;
begin
  Result := YAML.Types.YAMLBoolean(AValue);
end;

function YAMLNull: TYAMLScalar;
begin
  Result := YAML.Types.YAMLNull;
end;

function YAMLDateTime(AValue: TDateTime): TYAMLScalar;
begin
  Result := YAML.Types.YAMLDateTime(AValue);
end;

function YAMLSequence(const AItems: array of const): TYAMLSequence;
begin
  Result := YAML.Types.YAMLSequence(AItems);
end;

function YAMLMapping(const APairs: array of const): TYAMLMapping;
begin
  Result := YAML.Types.YAMLMapping(APairs);
end;

function ParseYAML(const AText: RawByteString): TYAMLDocument;
begin
  Result := ComposeYAML(AText, DefaultYAMLParseOptions);
end;

function ParseYAML(const AText: RawByteString; const AOptions: TYAMLParseOptions): TYAMLDocument;
begin
  Result := ComposeYAML(AText, AOptions);
end;

function ParseYAMLFromFile(const AFileName: string): TYAMLDocument;
begin
  Result := ComposeYAML(ReadFile(AFileName, DefaultYAMLParseOptions), DefaultYAMLParseOptions);
end;

function ParseYAMLFromFile(const AFileName: string; const AOptions: TYAMLParseOptions): TYAMLDocument;
begin
  Result := ComposeYAML(ReadFile(AFileName, AOptions), AOptions);
end;

function ParseYAMLFromStream(AStream: TStream): TYAMLDocument;
begin
  Result := ComposeYAML(ReadAll(AStream, DefaultYAMLParseOptions), DefaultYAMLParseOptions);
end;

function ParseYAMLFromStream(AStream: TStream; const AOptions: TYAMLParseOptions): TYAMLDocument;
begin
  Result := ComposeYAML(ReadAll(AStream, AOptions), AOptions);
end;

function ParseYAMLAll(const AText: RawByteString): TYAMLStream;
begin
  Result := ComposeYAMLAll(AText, DefaultYAMLParseOptions);
end;

function ParseYAMLAll(const AText: RawByteString; const AOptions: TYAMLParseOptions): TYAMLStream;
begin
  Result := ComposeYAMLAll(AText, AOptions);
end;

function ParseYAMLAllFromFile(const AFileName: string): TYAMLStream;
begin
  Result := ComposeYAMLAll(ReadFile(AFileName, DefaultYAMLParseOptions), DefaultYAMLParseOptions);
end;

function ParseYAMLAllFromFile(const AFileName: string; const AOptions: TYAMLParseOptions): TYAMLStream;
begin
  Result := ComposeYAMLAll(ReadFile(AFileName, AOptions), AOptions);
end;

function ParseYAMLAllFromStream(AStream: TStream): TYAMLStream;
begin
  Result := ComposeYAMLAll(ReadAll(AStream, DefaultYAMLParseOptions), DefaultYAMLParseOptions);
end;

function ParseYAMLAllFromStream(AStream: TStream; const AOptions: TYAMLParseOptions): TYAMLStream;
begin
  Result := ComposeYAMLAll(ReadAll(AStream, AOptions), AOptions);
end;

{ Writing }

function DefaultYAMLEmitOptions: TYAMLEmitOptions;
begin
  Result := YAML.Types.DefaultYAMLEmitOptions;
end;

function SerializeYAML(ADocument: TYAMLDocument): string;
begin
  Result := SerializeYAMLDocument(ADocument, DefaultYAMLEmitOptions);
end;

function SerializeYAML(ADocument: TYAMLDocument; const AOptions: TYAMLEmitOptions): string;
begin
  Result := SerializeYAMLDocument(ADocument, AOptions);
end;

function SerializeYAML(ANode: TYAMLNode): string;
begin
  Result := SerializeYAMLNode(ANode, DefaultYAMLEmitOptions);
end;

function SerializeYAML(ANode: TYAMLNode; const AOptions: TYAMLEmitOptions): string;
begin
  Result := SerializeYAMLNode(ANode, AOptions);
end;

function SerializeYAML(AStream: TYAMLStream): string;
begin
  Result := SerializeYAMLStream(AStream, DefaultYAMLEmitOptions);
end;

function SerializeYAML(AStream: TYAMLStream; const AOptions: TYAMLEmitOptions): string;
begin
  Result := SerializeYAMLStream(AStream, AOptions);
end;

{ Writes the text, replacing the file; False if the file cannot be written }
function WriteFile(const AText, AFileName: string): Boolean;
var
  Stream: TFileStream;
begin
  try
    Stream := TFileStream.Create(AFileName, fmCreate);
    try
      WriteYAMLText(AText, Stream);
    finally
      Stream.Free;
    end;
    Result := True;
  except
    on EStreamError do
      Result := False;
    on EInOutError do
      Result := False;
  end;
end;

function SerializeYAMLToFile(ADocument: TYAMLDocument; const AFileName: string): Boolean;
begin
  Result := WriteFile(SerializeYAML(ADocument), AFileName);
end;

function SerializeYAMLToFile(ADocument: TYAMLDocument; const AFileName: string;
  const AOptions: TYAMLEmitOptions): Boolean;
begin
  Result := WriteFile(SerializeYAML(ADocument, AOptions), AFileName);
end;

function SerializeYAMLToFile(AStream: TYAMLStream; const AFileName: string): Boolean;
begin
  Result := WriteFile(SerializeYAML(AStream), AFileName);
end;

function SerializeYAMLToFile(AStream: TYAMLStream; const AFileName: string;
  const AOptions: TYAMLEmitOptions): Boolean;
begin
  Result := WriteFile(SerializeYAML(AStream, AOptions), AFileName);
end;

procedure SerializeYAMLToStream(ADocument: TYAMLDocument; AStream: TStream);
begin
  WriteYAMLText(SerializeYAML(ADocument), AStream);
end;

procedure SerializeYAMLToStream(ADocument: TYAMLDocument; AStream: TStream;
  const AOptions: TYAMLEmitOptions);
begin
  WriteYAMLText(SerializeYAML(ADocument, AOptions), AStream);
end;

procedure SerializeYAMLAllToStream(ADocuments: TYAMLStream; ADestination: TStream);
begin
  SerializeYAMLAllToStream(ADocuments, ADestination, DefaultYAMLEmitOptions);
end;

procedure SerializeYAMLAllToStream(ADocuments: TYAMLStream; ADestination: TStream;
  const AOptions: TYAMLEmitOptions);
begin
  SerializeYAMLStreamToStream(ADocuments, ADestination, AOptions);
end;

end.
