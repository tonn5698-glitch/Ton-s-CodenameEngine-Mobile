package com.yoshman29.codenameengine.docs;

import android.database.Cursor;
import android.database.MatrixCursor;
import android.os.CancellationSignal;
import android.os.ParcelFileDescriptor;
import android.provider.DocumentsContract.Document;
import android.provider.DocumentsContract.Root;
import android.provider.DocumentsProvider;

import java.io.File;
import java.io.FileNotFoundException;
import java.io.IOException;

/**
 * Exposes the engine's data folder (getExternalFilesDir, i.e. Android/data/<pkg>/files)
 * as a "CodenameEngine" root in the Files app, so mods can be copied to <files>/mods/.
 *
 * Document IDs are paths relative to the root folder ("" = root, "mods/bikini-horrors" etc.).
 */
public class CneDocumentsProvider extends DocumentsProvider {

    private static final String ROOT_ID = "codename_data";
    private static final String ROOT_TITLE = "CodenameEngine";
    private static final String ROOT_SUMMARY = "Mods (Android/data)";

    private static final String[] DEFAULT_ROOT_PROJECTION = {
        Root.COLUMN_ROOT_ID, Root.COLUMN_FLAGS, Root.COLUMN_TITLE, Root.COLUMN_SUMMARY,
        Root.COLUMN_DOCUMENT_ID, Root.COLUMN_AVAILABLE_BYTES, Root.COLUMN_MIME_TYPES
    };

    private static final String[] DEFAULT_DOCUMENT_PROJECTION = {
        Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE,
        Document.COLUMN_FLAGS, Document.COLUMN_SIZE, Document.COLUMN_LAST_MODIFIED
    };

    @Override
    public boolean onCreate() {
        return true;
    }

    private File baseDir() {
        return getContext().getExternalFilesDir(null);
    }

    /** Resolves a document ID to a file, refusing anything outside the base folder. */
    private File resolve(String documentId) throws FileNotFoundException {
        File base = baseDir();
        if (base == null) throw new FileNotFoundException("External files dir unavailable");
        try {
            File file = (documentId == null || documentId.isEmpty()) ? base : new File(base, documentId);
            String basePath = base.getCanonicalPath();
            String filePath = file.getCanonicalPath();
            if (!filePath.equals(basePath) && !filePath.startsWith(basePath + File.separator)) {
                throw new FileNotFoundException("Path outside root: " + documentId);
            }
            return file;
        } catch (IOException e) {
            throw new FileNotFoundException(e.getMessage());
        }
    }

    private String relativeId(File file) throws IOException {
        String basePath = baseDir().getCanonicalPath();
        String filePath = file.getCanonicalPath();
        if (filePath.equals(basePath)) return "";
        return filePath.substring(basePath.length() + 1);
    }

    @Override
    public Cursor queryRoots(String[] projection) {
        MatrixCursor result = new MatrixCursor(projection != null ? projection : DEFAULT_ROOT_PROJECTION);
        File base = baseDir();
        if (base == null) return result;

        MatrixCursor.RowBuilder row = result.newRow();
        row.add(Root.COLUMN_ROOT_ID, ROOT_ID);
        row.add(Root.COLUMN_DOCUMENT_ID, "");
        row.add(Root.COLUMN_TITLE, ROOT_TITLE);
        row.add(Root.COLUMN_SUMMARY, ROOT_SUMMARY);
        row.add(Root.COLUMN_FLAGS, Root.FLAG_SUPPORTS_CREATE | Root.FLAG_LOCAL_ONLY);
        row.add(Root.COLUMN_AVAILABLE_BYTES, base.getFreeSpace());
        row.add(Root.COLUMN_MIME_TYPES, "*/*");
        return result;
    }

    @Override
    public Cursor queryDocument(String documentId, String[] projection) throws FileNotFoundException {
        MatrixCursor result = new MatrixCursor(projection != null ? projection : DEFAULT_DOCUMENT_PROJECTION);
        includeFile(result, resolve(documentId));
        return result;
    }

    @Override
    public Cursor queryChildDocuments(String parentDocumentId, String[] projection, String sortOrder)
            throws FileNotFoundException {
        MatrixCursor result = new MatrixCursor(projection != null ? projection : DEFAULT_DOCUMENT_PROJECTION);
        File parent = resolve(parentDocumentId);
        File[] children = parent.listFiles();
        if (children != null) {
            for (File child : children) includeFile(result, child);
        }
        return result;
    }

    @Override
    public ParcelFileDescriptor openDocument(String documentId, String mode, CancellationSignal signal)
            throws FileNotFoundException {
        File file = resolve(documentId);
        return ParcelFileDescriptor.open(file, ParcelFileDescriptor.parseMode(mode));
    }

    @Override
    public String createDocument(String parentDocumentId, String mimeType, String displayName)
            throws FileNotFoundException {
        File parent = resolve(parentDocumentId);
        File target = new File(parent, displayName);
        try {
            boolean ok = Document.MIME_TYPE_DIR.equals(mimeType) ? target.mkdir() : target.createNewFile();
            if (!ok) throw new FileNotFoundException("Could not create " + displayName);
            return relativeId(target);
        } catch (IOException e) {
            throw new FileNotFoundException(e.getMessage());
        }
    }

    @Override
    public void deleteDocument(String documentId) throws FileNotFoundException {
        File file = resolve(documentId);
        if (documentId == null || documentId.isEmpty()) throw new FileNotFoundException("Cannot delete root");
        if (!deleteRecursively(file)) throw new FileNotFoundException("Could not delete " + documentId);
    }

    @Override
    public String getDocumentType(String documentId) throws FileNotFoundException {
        return getMimeType(resolve(documentId));
    }

    @Override
    public boolean isChildDocument(String parentDocumentId, String documentId) {
        if (parentDocumentId == null || parentDocumentId.isEmpty()) return true;
        return documentId != null && documentId.startsWith(parentDocumentId + "/");
    }

    private void includeFile(MatrixCursor result, File file) throws FileNotFoundException {
        try {
            String id = relativeId(file);
            String name = id.isEmpty() ? ROOT_TITLE : file.getName();
            int flags = file.isDirectory()
                ? Document.FLAG_DIR_SUPPORTS_CREATE | Document.FLAG_SUPPORTS_DELETE
                : Document.FLAG_SUPPORTS_WRITE | Document.FLAG_SUPPORTS_DELETE;

            MatrixCursor.RowBuilder row = result.newRow();
            row.add(Document.COLUMN_DOCUMENT_ID, id);
            row.add(Document.COLUMN_DISPLAY_NAME, name);
            row.add(Document.COLUMN_MIME_TYPE, getMimeType(file));
            row.add(Document.COLUMN_FLAGS, flags);
            row.add(Document.COLUMN_SIZE, file.isDirectory() ? null : file.length());
            row.add(Document.COLUMN_LAST_MODIFIED, file.lastModified());
        } catch (IOException e) {
            throw new FileNotFoundException(e.getMessage());
        }
    }

    private static String getMimeType(File file) {
        if (file.isDirectory()) return Document.MIME_TYPE_DIR;
        String name = file.getName();
        int dot = name.lastIndexOf('.');
        if (dot >= 0) {
            String ext = name.substring(dot + 1).toLowerCase();
            String mime = android.webkit.MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext);
            if (mime != null) return mime;
        }
        return "application/octet-stream";
    }

    private static boolean deleteRecursively(File file) {
        if (file.isDirectory()) {
            File[] children = file.listFiles();
            if (children != null) {
                for (File child : children) {
                    if (!deleteRecursively(child)) return false;
                }
            }
        }
        return file.delete();
    }
}
