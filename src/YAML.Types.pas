{ YAML.Types.pas
  Shared types for yaml-fp: input positions and exceptions.
  Node classes arrive with the composer (milestone M3).
}
unit YAML.Types;

{$mode objfpc}{$H+}{$J-}

interface

uses
  SysUtils;

type
  { A position in the input.
    Line and Column count from 1. Offset counts bytes from 0. }
  TYAMLMark = record
    Offset: SizeInt;
    Line: Integer;
    Column: Integer;
  end;

  { Base class of every yaml-fp exception.
    Also raised when a typed accessor meets a value of another type. }
  EYAMLException = class(Exception);

  { Raised for input that is not valid YAML.
    The message ends with the position, e.g.
    'mapping values are not allowed here at line 3, column 7'. }
  EYAMLParserException = class(EYAMLException)
  private
    FReason: string;
    FMark: TYAMLMark;
  public
    { @param AReason What is wrong, without the position
      @param AMark Where the problem was found }
    constructor Create(const AReason: string; const AMark: TYAMLMark);
    { What is wrong, without the position }
    property Reason: string read FReason;
    { Where the problem was found }
    property Mark: TYAMLMark read FMark;
    { 1-based line of the problem }
    property Line: Integer read FMark.Line;
    { 1-based column of the problem }
    property Column: Integer read FMark.Column;
  end;

  { Raised when a node tree or event stream cannot be written as YAML }
  EYAMLEmitterException = class(EYAMLException);

{ Builds a TYAMLMark
  @param ALine 1-based line
  @param AColumn 1-based column
  @param AOffset 0-based byte offset
  @returns The position record }
function YAMLMark(ALine, AColumn: Integer; AOffset: SizeInt = 0): TYAMLMark;

implementation

function YAMLMark(ALine, AColumn: Integer; AOffset: SizeInt): TYAMLMark;
begin
  Result.Offset := AOffset;
  Result.Line := ALine;
  Result.Column := AColumn;
end;

constructor EYAMLParserException.Create(const AReason: string; const AMark: TYAMLMark);
begin
  inherited CreateFmt('%s at line %d, column %d', [AReason, AMark.Line, AMark.Column]);
  FReason := AReason;
  FMark := AMark;
end;

end.
